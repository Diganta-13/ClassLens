from fastapi import APIRouter

router = APIRouter(tags=["health"])


@router.get("/health")
def health_check() -> dict[str, str]:
    """Basic health-check endpoint."""
    return {"status": "ok", "service": "classlens-backend"}
