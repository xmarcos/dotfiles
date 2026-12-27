from pathlib import Path
import platform
import sys


def main():
    if platform.system() != "Linux" or sys.version_info[:2] != (3, 13):
        raise SystemExit("Expected Linux and Python 3.13 from the Dev Container")

    workspace = Path(__file__).resolve().parent
    if not (workspace / ".devcontainer" / "devcontainer.json").is_file():
        raise SystemExit("The workspace files are missing inside the container")

    print(f"OK: Python {platform.python_version()} on Linux ({platform.machine()})")


if __name__ == "__main__":
    main()
