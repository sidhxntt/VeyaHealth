"""What the app checks at launch and when it comes back, before sign-in: the oldest version still allowed (older
apps show "Update Veya Health"), where to get the new one, and which features are switched on. Changing these is an
edit to the server's settings, not an App Store release."""

from typing import Annotated

from fastapi import APIRouter, Header, Response

from app.config import get_settings
from app.observability import metrics
from app.security.tokens import token_user
from app.services import ratelimit

router = APIRouter(prefix="/v1/app", tags=["app"])


@router.get("/config")
async def app_config(
    response: Response,
    authorization: Annotated[str | None, Header()] = None,
    x_ios_version: Annotated[str | None, Header()] = None,
) -> dict:
    # Asked at launch and on returning to the app: counted as an "open" by iOS version, for signed-in apps only and
    # at most 30 an hour each, so nobody can fake opens. The answer itself is the same for everyone.
    if authorization and authorization.startswith("Bearer "):
        user_id = token_user(authorization.removeprefix("Bearer "))
        if user_id and await ratelimit.allow_window(f"opens:{user_id}", 30, 3600):
            metrics.app_opens.labels(ios=metrics.ios_version(x_ios_version)).inc()
    settings = get_settings()
    response.headers["Cache-Control"] = "public, max-age=300"
    return {
        "minimum_version": settings.min_app_version or None,
        "app_store_url": settings.app_store_url or None,
        "features": {
            "care": settings.feature_care,
            "document_reading": settings.feature_document_reading,
            "magazine": settings.feature_magazine,
        },
    }
