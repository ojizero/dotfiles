"""Run gnome-lid-screen-off against fake busctl and gdbus commands."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'gnome-lid-screen-off'

# The lid state and Mutter's PowerSaveMode are files. set-property is logged.
BUSCTL = '''#!/bin/sh
case "$*" in
  *LidIsClosed*) echo "b $(cat "$LID")" ;;
  '--user get-property '*) echo "i $(cat "$MODE")" ;;
  '--user set-property '*) echo "$*" >> "$SET_LOG"; echo "$8" > "$MODE" ;;
  *) exit 1 ;;
esac
'''

# The session monitor wakes the screen once and reports the signal, as
# Mutter does, then keeps running. The system monitor stops after that, so
# the script must stop the session monitor itself and exit.
GDBUS = '''#!/bin/sh
case "$*" in
  *--session*)
    if test -n "$WAKE"; then
      echo 0 > "$MODE"
      echo "PropertiesChanged ('org.gnome.Mutter.DisplayConfig', {'PowerSaveMode': <0>}, @as [])"
    fi
    touch "$MONITORED"
    exec sleep 30 ;;
  *--system*)
    while ! test -f "$MONITORED"; do sleep 0.05; done ;;
esac
'''


class LidScreenOffTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        bin_dir = self.root / 'bin'
        bin_dir.mkdir()
        for name, source in [('busctl', BUSCTL), ('gdbus', GDBUS)]:
            (bin_dir / name).write_text(source)
            (bin_dir / name).chmod(0o755)
        self.env = dict(os.environ, PATH=f'{bin_dir}:{os.environ["PATH"]}',
                        LID=str(self.root / 'lid'), MODE=str(self.root / 'mode'),
                        SET_LOG=str(self.root / 'set.log'),
                        MONITORED=str(self.root / 'monitored'))

    def run_script(self, lid, mode, wake=False):
        (self.root / 'lid').write_text(lid)
        (self.root / 'mode').write_text(mode)
        env = dict(self.env, WAKE='1' if wake else '')
        result = subprocess.run(['bash', str(SCRIPT)], env=env, capture_output=True,
                                text=True, timeout=10)
        log = self.root / 'set.log'
        return result, log.read_text().splitlines() if log.exists() else []

    def test_closed_lid_turns_a_lit_screen_off_at_start(self):
        result, sets = self.run_script('true', '0')
        self.assertEqual(len(sets), 1)
        self.assertTrue(sets[0].endswith('PowerSaveMode i 3'))
        # A stopped monitor is a failure, so systemd restarts the service.
        # The timeout in run_script fails the test if the other monitor runs on.
        self.assertEqual(result.returncode, 1)
        self.assertIn('monitor stopped', result.stderr)

    def test_closed_lid_turns_the_screen_off_again_after_a_wake(self):
        result, sets = self.run_script('true', '3', wake=True)
        self.assertEqual(len(sets), 1)
        self.assertEqual((self.root / 'mode').read_text().strip(), '3')

    def test_open_lid_leaves_the_screen_alone(self):
        result, sets = self.run_script('false', '0', wake=True)
        self.assertEqual(sets, [])

    def test_screen_that_is_already_off_is_left_alone(self):
        result, sets = self.run_script('true', '3')
        self.assertEqual(sets, [])


if __name__ == '__main__':
    unittest.main()
