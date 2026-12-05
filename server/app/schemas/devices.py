from typing import Literal

from pydantic import BaseModel, Field


class DeviceIn(BaseModel):
    # The APNs device token, as hex.
    token: str = Field(pattern=r"^[0-9a-fA-F]{32,200}$")
    # `sandbox` for simulator and Xcode builds, `production` for TestFlight and the App Store.
    environment: Literal["sandbox", "production"] = "sandbox"


class DeviceOut(BaseModel):
    environment: str


class TestPushOut(BaseModel):
    queued: bool
    devices: int
    apns: bool
