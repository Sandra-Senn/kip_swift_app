"""Smoke tests verifying that the package is importable and runnable."""

from kip_project import main


def test_main_prints_greeting(capsys):
    """The entry point should print the greeting to stdout."""
    main()
    captured = capsys.readouterr()
    assert "Hello from kip-project!" in captured.out
