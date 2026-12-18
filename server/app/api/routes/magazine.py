"""The weekly health magazine: the newest issue there is (see app/services/magazine.py). Only reads: issues are
written by the worker on its schedule, never because someone asked for one. The app fetches it in the background and
keeps it, so the magazine opens on a finished issue."""

from fastapi import APIRouter

from app.api.deps import CurrentUser
from app.config import get_settings
from app.services import magazine

router = APIRouter(prefix="/v1/magazine", tags=["magazine"])


@router.get("")
async def latest_issue(user: CurrentUser) -> dict:
    """`status`: "ready" (`issue` is the newest issue: this week's, or last week's until this week's is written),
    "none" (no issue has been written yet) or "off" (the magazine is switched off)."""
    if not get_settings().feature_magazine:
        return {"status": "off", "issue": None}
    issue, _ = await magazine.latest()
    if issue is None:
        return {"status": "none", "issue": None}
    return {"status": "ready", "issue": issue.model_dump(mode="json")}
