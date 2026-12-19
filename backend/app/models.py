from sqlalchemy import String, Float, Boolean, DateTime, Integer, JSON, func, Text
from sqlalchemy.orm import Mapped, mapped_column
from .database import Base


class Telemetry(Base):
    __tablename__ = "telemetry"
    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    device_id: Mapped[str] = mapped_column(String(80), index=True)
    voltage_v: Mapped[float | None] = mapped_column(Float, nullable=True)
    current_a: Mapped[float | None] = mapped_column(Float, nullable=True)
    apparent_power_va: Mapped[float | None] = mapped_column(Float, nullable=True)
    apparent_energy_vah: Mapped[float | None] = mapped_column(Float, nullable=True)
    temperature_c: Mapped[float | None] = mapped_column(Float, nullable=True)
    relay_on: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    load_connected: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    fault_code: Mapped[int | None] = mapped_column(Integer, nullable=True)
    raw: Mapped[dict] = mapped_column(JSON)
    created_at: Mapped[object] = mapped_column(DateTime(timezone=True), server_default=func.now(), index=True)


class DeviceState(Base):
    __tablename__ = "device_state"
    device_id: Mapped[str] = mapped_column(String(80), primary_key=True)
    online: Mapped[bool] = mapped_column(Boolean, default=False)
    relay_on: Mapped[bool] = mapped_column(Boolean, default=False)
    fault_code: Mapped[int] = mapped_column(Integer, default=0)
    last_seen: Mapped[object | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_telemetry: Mapped[dict | None] = mapped_column(JSON, nullable=True)


class DeviceEvent(Base):
    __tablename__ = "device_events"
    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    device_id: Mapped[str] = mapped_column(String(80), index=True)
    event_type: Mapped[str] = mapped_column(String(50), index=True)
    severity: Mapped[str] = mapped_column(String(20), default="info")
    message: Mapped[str] = mapped_column(Text)
    payload: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[object] = mapped_column(DateTime(timezone=True), server_default=func.now(), index=True)


class DeviceCommand(Base):
    __tablename__ = "device_commands"
    command_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    device_id: Mapped[str] = mapped_column(String(80), index=True)
    command: Mapped[str] = mapped_column(String(40))
    payload: Mapped[dict] = mapped_column(JSON)
    state: Mapped[str] = mapped_column(String(20), default="queued")
    accepted: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    response_message: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[object] = mapped_column(DateTime(timezone=True), server_default=func.now(), index=True)
    acknowledged_at: Mapped[object | None] = mapped_column(DateTime(timezone=True), nullable=True)
