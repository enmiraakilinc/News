"""claude_bridge testleri: komut çalıştırma aracı yok, anahtarlar alt sürece geçmiyor."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location('claude_bridge', Path(__file__).with_name('claude_bridge.py'))
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)


class ClaudeBridgeTests(unittest.TestCase):
    def test_restricted_tools_stdin_and_filtered_env(self):
        process = Mock(returncode=0)
        process.poll.return_value = 0

        def start(arguments, **kwargs):
            self.assertEqual(arguments[arguments.index('--tools') + 1], 'Read,Edit,Write,Glob,Grep')
            self.assertNotIn('--dangerously-skip-permissions', arguments)
            self.assertNotIn('private request', ' '.join(arguments))
            self.assertNotIn('ANTHROPIC_API_KEY', kwargs['env'])
            self.assertNotIn('PC_SECRET', kwargs['env'])
            kwargs['stdout'].write('Tamam'.encode())
            return process

        with patch.dict(bridge.os.environ, {'ANTHROPIC_API_KEY': 'x', 'PC_SECRET': 'x'}), \
                patch.object(bridge.subprocess, 'Popen', side_effect=start):
            self.assertEqual(bridge.run_claude('private request', Path('.'), 'claude')['text'], 'Tamam')
        self.assertIn(b'private request', process.stdin.write.call_args.args[0])


if __name__ == '__main__':
    unittest.main()
