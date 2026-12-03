#!/usr/bin/python3
"""Stable user CLI entry; preserve only provider routing for Dayflow's isolated runs."""
import json
import os
import pathlib
import re
import sys


def is_dayflow_call(args, in_dayflow_directory):
    options = args[:args.index('--')] if '--' in args else args
    overrides = [options[i + 1] for i, value in enumerate(options[:-1]) if value in ('-c', '--config')]
    fingerprint = ('exec' in options and '--json' in options
                   and 'rmcp_client=false' in overrides and 'web_search=disabled' in overrides)
    return '--ignore-user-config' in options and (in_dayflow_directory or fingerprint)


def dayflow_arguments(args, config):
    boundary = args.index('--') if '--' in args else len(args)
    options = args[:boundary]
    if '--ignore-user-config' not in options:
        return args
    if any(value.startswith('model_provider=') for value in options):
        return args
    provider = config.get('model_provider', 'openai')
    settings = config.get('model_providers', {}).get(provider)
    if settings is None:
        if provider == 'openai':
            return args
        raise ValueError('Configured provider has no definition; refusing to change endpoint.')
    if not re.fullmatch(r'[A-Za-z0-9_-]+', provider):
        raise ValueError('Unsupported provider identifier.')
    if settings.get('experimental_bearer_token') or settings.get('http_headers'):
        raise ValueError('Provider contains inline credentials/headers; use environment credentials before applying this compatibility bridge.')
    allowed = {
        'name', 'base_url', 'model_catalog_url', 'wire_api', 'requires_openai_auth',
        'env_key', 'supports_websockets', 'request_max_retries', 'stream_max_retries',
        'stream_idle_timeout_ms',
    }
    overrides = ['-c', 'model_provider=' + json.dumps(provider)]
    for key in sorted(allowed & settings.keys()):
        value = settings[key]
        if isinstance(value, (str, bool, int)):
            overrides += ['-c', 'model_providers.' + provider + '.' + key + '=' + json.dumps(value)]
    cleaned = []
    index = 0
    while index < len(options):
        if options[index] in ('-c', '--config') and options[index + 1:index + 2] == ['rmcp_client=false']:
            index += 2
            continue
        cleaned.append(options[index])
        index += 1
    configured_model = config.get('model')
    if isinstance(configured_model, str) and configured_model:
        model_index = next((i for i, value in enumerate(cleaned[:-1]) if value in ('-m', '--model')), None)
        if model_index is None:
            cleaned += ['-m', configured_model]
        elif cleaned[model_index + 1] == 'gpt-5.2':
            # Dayflow 2.9.5 hardcodes this unsupported legacy text model.
            # Other explicit models (including image models) remain unchanged.
            cleaned[model_index + 1] = configured_model
    return cleaned + overrides + args[boundary:]


def executable():
    candidates = [
        '/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex',
        '/Applications/Codex.app/Contents/Resources/codex',
        '/Applications/ChatGPT.app/Contents/Resources/codex',
    ]
    for value in candidates:
        if os.access(value, os.X_OK):
            return value
    raise ValueError('Codex executable not found in ChatGPT.app or Codex.app.')


def main():
    args = sys.argv[1:]
    # A normal Terminal invocation remains a transparent passthrough.
    # Match Dayflow's dedicated work directory, never prompt text or env secrets.
    cwd = pathlib.Path.cwd()
    dayflow_cwd = pathlib.Path.home() / 'Library/Application Support/Dayflow/chatcli'
    if is_dayflow_call(args, cwd == dayflow_cwd):
        try:
            import tomllib
        except ImportError:
            from pip._vendor import tomli as tomllib
        config_file = pathlib.Path(os.environ.get('CODEX_HOME', str(pathlib.Path.home() / '.codex'))) / 'config.toml'
        config = tomllib.loads(config_file.read_text()) if config_file.exists() else {}
        args = dayflow_arguments(args, config)
    binary = executable()
    os.execv(binary, [binary] + args)


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        # Never print config contents or credential values.
        print('Codex launcher: ' + str(error), file=sys.stderr)
        sys.exit(1)
