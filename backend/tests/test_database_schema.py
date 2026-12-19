"""Lightweight persistence smoke test; run with `python -m unittest discover -s tests`."""
import unittest
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

from app.database import Base
from app.models import DeviceCommand, DeviceEvent, DeviceState, Telemetry


class DatabaseSchemaTests(unittest.TestCase):
    def test_tables_and_records_round_trip(self):
        engine = create_engine("sqlite:///:memory:")
        Base.metadata.create_all(engine)
        Session = sessionmaker(bind=engine)
        with Session() as db:
            db.add(DeviceState(device_id="smartplug-test", online=True))
            db.add(Telemetry(device_id="smartplug-test", voltage_v=230.0, current_a=0.5,
                             apparent_power_va=115.0, apparent_energy_vah=1.0,
                             temperature_c=31.0, relay_on=False, load_connected=True,
                             fault_code=0, raw={"voltageV": 230.0}))
            db.add(DeviceEvent(device_id="smartplug-test", event_type="test",
                               severity="info", message="schema test", payload={}))
            db.add(DeviceCommand(command_id="test-command", device_id="smartplug-test",
                                 command="set_relay", payload={"on": False}, state="queued"))
            db.commit()
            self.assertIsNotNone(db.get(DeviceState, "smartplug-test"))
            self.assertIsNotNone(db.get(DeviceCommand, "test-command"))
            self.assertEqual(db.query(Telemetry).count(), 1)
            self.assertEqual(db.query(DeviceEvent).count(), 1)
        engine.dispose()


if __name__ == "__main__":
    unittest.main()
