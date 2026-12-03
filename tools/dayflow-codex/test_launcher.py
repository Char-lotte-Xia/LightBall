import importlib.util
import pathlib
import unittest

SPEC = importlib.util.spec_from_file_location('launcher', pathlib.Path(__file__).with_name('codex-launcher.py'))
launcher = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(launcher)


class LauncherChecks(unittest.TestCase):
    def setUp(self):
        self.config = {
            'model': 'working-model',
            'model_provider': 'work',
            'model_providers': {'work': {
                'name': 'Work', 'base_url': 'https://service.example/v1',
                'wire_api': 'responses', 'requires_openai_auth': True}},
            'mcp_servers': {'unrelated': {'command': 'never-run'}},
        }

    def test_dayflow_retains_endpoint_without_loading_mcp(self):
        args = ['exec', '--json', '--ignore-user-config', '-m', 'test-model', '-c', 'rmcp_client=false', '--', 'hello']
        result = launcher.dayflow_arguments(args, self.config)
        self.assertIn('model_provider="work"', result)
        self.assertIn('model_providers.work.base_url="https://service.example/v1"', result)
        self.assertIn('--ignore-user-config', result)
        self.assertNotIn('rmcp_client=false', result)
        self.assertNotIn('never-run', ' '.join(result))
        self.assertEqual(result[-2:], ['--', 'hello'])
        self.assertIn('test-model', result)

    def test_resume_and_explicit_provider_are_preserved(self):
        args = ['exec', 'resume', 'thread-123', '--ignore-user-config', '-c', 'model_provider="other"', '--', 'continue']
        self.assertEqual(launcher.dayflow_arguments(args, self.config), args)

    def test_normal_cli_is_not_reconfigured(self):
        args = ['exec', '--', '--ignore-user-config']
        self.assertEqual(launcher.dayflow_arguments(args, self.config), args)
        self.assertEqual(launcher.dayflow_arguments(['--version'], self.config), ['--version'])

    def test_unknown_provider_fails_instead_of_using_wrong_endpoint(self):
        with self.assertRaises(ValueError):
            launcher.dayflow_arguments(['exec', '--ignore-user-config'], {'model_provider': 'missing'})

    def test_no_secrets_are_copied_to_arguments(self):
        self.config['model_providers']['work']['experimental_bearer_token'] = 'DO-NOT-EXPOSE'
        with self.assertRaises(ValueError):
            launcher.dayflow_arguments(['exec', '--ignore-user-config'], self.config)

    def test_legacy_or_unspecified_model_uses_configured_model(self):
        result = launcher.dayflow_arguments(['exec', '--ignore-user-config', '-m', 'gpt-5.2'], self.config)
        self.assertEqual(result[result.index('-m') + 1], 'working-model')
        result = launcher.dayflow_arguments(['exec', '--ignore-user-config'], self.config)
        self.assertEqual(result[result.index('-m') + 1], 'working-model')

    def test_connection_test_in_temp_directory_is_recognized(self):
        self.assertTrue(launcher.is_dayflow_call(['exec', '--json', '--ignore-user-config', '-c', 'rmcp_client=false', '-c', 'web_search=disabled'], False))
        self.assertFalse(launcher.is_dayflow_call(['exec', '--ignore-user-config', '--', 'rmcp_client=false'], False))


if __name__ == '__main__':
    unittest.main()
