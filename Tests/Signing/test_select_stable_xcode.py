import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SELECTOR = ROOT / "scripts/select-stable-xcode.py"


class SelectStableXcodeTests(unittest.TestCase):
    def test_discovers_codemagic_style_xcode_app_and_skips_major_27(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            for app_name, version in (("Xcode.app", "26.4"), ("Xcode-27.app", "27.2")):
                executable = applications / app_name / "Contents/Developer/usr/bin/xcodebuild"
                executable.parent.mkdir(parents=True)
                executable.write_text(
                    "#!/bin/sh\nprintf 'Xcode " + version + "\\nBuildVersion test\\n'\n",
                    encoding="utf-8",
                )
                executable.chmod(0o755)

            environment = os.environ.copy()
            environment["XCODE_APPS_PATH"] = str(applications)
            environment.pop("DEVELOPER_DIR", None)
            result = subprocess.run(
                [sys.executable, str(SELECTOR)],
                env=environment,
                capture_output=True,
                text=True,
                check=True,
            )

            self.assertEqual(result.stdout.strip(), str(applications / "Xcode.app"))
            self.assertIn("Xcode 26.4", result.stderr)

    def test_fails_clearly_when_only_xcode_27_is_available(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            executable = applications / "Xcode.app/Contents/Developer/usr/bin/xcodebuild"
            executable.parent.mkdir(parents=True)
            executable.write_text("#!/bin/sh\necho 'Xcode 27.2'\n", encoding="utf-8")
            executable.chmod(0o755)

            environment = os.environ.copy()
            environment["XCODE_APPS_PATH"] = str(applications)
            environment.pop("DEVELOPER_DIR", None)
            result = subprocess.run(
                [sys.executable, str(SELECTOR)],
                env=environment,
                capture_output=True,
                text=True,
            )

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Detected Xcode versions: 27.2", result.stderr)


if __name__ == "__main__":
    unittest.main()
