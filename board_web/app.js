const CONFIG = {
  apiBaseUrl: window.CLASSLENS_API_URL || "http://localhost:8000",
  wsBaseUrl: window.CLASSLENS_WS_URL || "ws://localhost:8000",
};

const statusBadge = document.getElementById("connection-status");
const statusMessage = document.getElementById("status-message");

async function checkBackendHealth() {
  try {
    const res = await fetch(`${CONFIG.apiBaseUrl}/health`);
    if (res.ok) {
      statusBadge.textContent = "Backend Connected";
      statusBadge.className = "badge badge-online";
      statusMessage.textContent = "Waiting for teacher pairing or active session.";
      return;
    }
  } catch (_) {
    // Backend unreachable
  }
  statusBadge.textContent = "Disconnected";
  statusBadge.className = "badge badge-offline";
  statusMessage.textContent = "Cannot reach ClassLens backend.";
}

checkBackendHealth();
