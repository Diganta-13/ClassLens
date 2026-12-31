import io
import threading
from dataclasses import dataclass
from typing import Any, Protocol

import numpy as np
from PIL import Image, ImageOps


class FaceModelUnavailableError(RuntimeError):
    """Raised when torch/facenet-pytorch are not installed in the current runtime."""


@dataclass
class FrameQuality:
    width: int
    height: int
    blur_score: float
    brightness: float
    is_acceptable: bool
    issues: list[str]


class FaceEngine(Protocol):
    """Injectable face detection & embedding interface."""

    def detect_and_align_face(self, image_bytes: bytes) -> Any | None: ...

    def compute_embedding(self, aligned_face: Any) -> list[float]: ...


def evaluate_frame_quality(image_bytes: bytes) -> FrameQuality:
    """Score image size, blur (Laplacian variance), and brightness using Pillow + NumPy."""
    img = ImageOps.exif_transpose(Image.open(io.BytesIO(image_bytes))).convert("L")
    width, height = img.size
    arr = np.asarray(img, dtype=np.float32)

    brightness = float(arr.mean())

    # 2D discrete Laplacian variance for blur estimation (no cv2 dependency needed)
    if height >= 3 and width >= 3:
        lap = (
            arr[:-2, 1:-1]
            + arr[2:, 1:-1]
            + arr[1:-1, :-2]
            + arr[1:-1, 2:]
            - 4.0 * arr[1:-1, 1:-1]
        )
        blur_score = float(lap.var())
    else:
        blur_score = 0.0

    issues: list[str] = []
    if width < 80 or height < 80:
        issues.append("Face image resolution too low")
    if blur_score < 20.0:
        issues.append("Image appears blurry")
    if brightness < 40.0:
        issues.append("Image too dark")
    elif brightness > 235.0:
        issues.append("Image overexposed")

    return FrameQuality(
        width=width,
        height=height,
        blur_score=round(blur_score, 2),
        brightness=round(brightness, 2),
        is_acceptable=len(issues) == 0,
        issues=issues,
    )


def cosine_similarity(emb_a: list[float] | np.ndarray, emb_b: list[float] | np.ndarray) -> float:
    """Return cosine similarity between two embeddings in [-1.0, 1.0]."""
    a = np.asarray(emb_a, dtype=np.float32)
    b = np.asarray(emb_b, dtype=np.float32)
    denom = float(np.linalg.norm(a) * np.linalg.norm(b))
    if denom == 0.0:
        return 0.0
    score = float(np.dot(a, b) / denom)
    return max(-1.0, min(1.0, score))


class FacenetPyTorchEngine:
    """Lazy wrapper around MTCNN + pretrained InceptionResnetV1 (VGGFace2)."""

    def __init__(self) -> None:
        self._mtcnn: Any | None = None
        self._resnet: Any | None = None
        self._torch: Any | None = None
        self._lock = threading.Lock()

    def _ensure_loaded(self) -> None:
        if self._mtcnn is not None and self._resnet is not None:
            return
        with self._lock:
            if self._mtcnn is not None and self._resnet is not None:
                return
            try:
                import torch
                from facenet_pytorch import InceptionResnetV1, MTCNN
            except ImportError as exc:
                raise FaceModelUnavailableError(
                    "torch and facenet-pytorch are required for live face inference "
                    "(use Python 3.11/3.12 deployment runtime)."
                ) from exc

            # PyTorch 2.6+ defaults torch.load(..., weights_only=True), which breaks
            # facenet-pytorch==2.5.3 loading legacy MTCNN checkpoint files.
            orig_torch_load = torch.load

            def _compat_load(*args: Any, **kwargs: Any) -> Any:
                kwargs.setdefault("weights_only", False)
                return orig_torch_load(*args, **kwargs)

            torch.load = _compat_load
            try:
                mtcnn = MTCNN(image_size=160, margin=14, keep_all=False, post_process=True)
                resnet = InceptionResnetV1(pretrained="vggface2").eval()
            finally:
                torch.load = orig_torch_load

            self._torch = torch
            self._mtcnn = mtcnn
            self._resnet = resnet

    def detect_and_align_face(self, image_bytes: bytes) -> Any | None:
        self._ensure_loaded()
        img = ImageOps.exif_transpose(Image.open(io.BytesIO(image_bytes))).convert("RGB")
        return self._mtcnn(img)  # type: ignore[misc]

    def compute_embedding(self, aligned_face: Any) -> list[float]:
        self._ensure_loaded()
        assert self._torch is not None and self._resnet is not None
        with self._torch.no_grad():
            emb = self._resnet(aligned_face.unsqueeze(0)).squeeze(0).cpu().numpy()
        norm = float(np.linalg.norm(emb))
        if norm > 0.0:
            emb = emb / norm
        return [float(x) for x in emb]


_default_engine: FaceEngine = FacenetPyTorchEngine()


def get_face_engine() -> FaceEngine:
    """FastAPI dependency returning the active FaceEngine."""
    return _default_engine
