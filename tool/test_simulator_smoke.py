import pathlib
import subprocess
import unittest
import tempfile
from unittest.mock import Mock, patch

import run_simulator_smoke as driver


class Screenshots(unittest.TestCase):
    def test_require_swift_handler_in_simulator_binary(self):
        with tempfile.TemporaryDirectory() as folder:
            app = pathlib.Path(folder)
            (app / "Runner").write_bytes(b"other")
            (app / "App.framework").mkdir()
            (app / "App.framework" / "App").write_bytes(b"keepSimulatorAwake")
            with self.assertRaisesRegex(RuntimeError, "handler missing"):
                driver.verify_native_driver(app)
            (app / "Runner.debug.dylib").write_bytes(b"keepSimulatorAwake")
            driver.verify_native_driver(app)
            (app / "Runner.debug.dylib").unlink()
            (app / "Runner").write_bytes(b"keepSimulatorAwake")
            driver.verify_native_driver(app)

    @patch.object(driver.time, "sleep")
    @patch.object(driver, "sim")
    def test_retry_only_accepts_new_content(self, sim, sleep):
        seen = {"previous"}
        check = Mock(side_effect=[
            subprocess.CalledProcessError(1, "blank"), "previous", "new"])
        driver.capture_frame("device", pathlib.Path("current.png"), seen, check=check)
        self.assertEqual(seen, {"previous", "new"})
        self.assertEqual(sim.call_count, 3)
        self.assertTrue(all(call.kwargs["timeout"] <= 24 for call in sim.call_args_list))

    @patch.object(driver.time, "sleep")
    @patch.object(driver, "sim")
    def test_timeout_is_a_failure_and_does_not_acknowledge_the_view(self, sim, sleep):
        sim.side_effect = subprocess.TimeoutExpired("simctl", 24)
        seen = set()
        with self.assertRaisesRegex(RuntimeError, "missing"):
            driver.capture_frame("device", pathlib.Path("missing.png"), seen)
        self.assertFalse(seen)
        self.assertEqual(sim.call_count, 3)


    @patch.object(driver.time, "sleep")
    @patch.object(driver.subprocess, "check_output")
    @patch.object(driver, "sim")
    def test_unpresented_sheet_cannot_publish_or_overwrite(self, sim, check, sleep):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "sheet.png"
            parent = path.with_name("parent.png")
            parent.write_bytes(b"parent")
            pending = path.with_suffix(".pending.png")
            sim.side_effect = lambda *args, **kwargs: pending.write_bytes(b"same")
            check.side_effect = subprocess.CalledProcessError(2, "parent still visible")
            seen = {"parent"}
            with self.assertRaises(RuntimeError):
                driver.capture_frame("device", path, seen, parent=parent)
            self.assertFalse(path.exists())
            self.assertFalse(pending.exists())
            self.assertEqual(seen, {"parent"})
            self.assertEqual(check.call_args.args[0][-1], str(parent))

    @patch.object(driver.time, "sleep")
    @patch.object(driver.subprocess, "check_output")
    @patch.object(driver, "sim")
    def test_late_sheet_is_checked_before_atomic_publish(self, sim, check, sleep):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "sheet.png"
            parent = path.with_name("parent.png")
            pending = path.with_suffix(".pending.png")
            sim.side_effect = lambda *args, **kwargs: pending.write_bytes(str(sim.call_count).encode())
            check.side_effect = ["parent"] * 3 + ["sheet"]
            seen = {"parent"}
            driver.capture_frame("device", path, seen, parent=parent)
            self.assertEqual(path.read_bytes(), b"4")
            self.assertEqual(seen, {"parent", "sheet"})
            self.assertFalse(pending.exists())


if __name__ == "__main__":
    unittest.main()
