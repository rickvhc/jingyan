"""Versioned one-request bridge for the personal library."""
import json
import signal
import sys
from pathlib import Path


def main():
    stopping = False

    def request_stop(signum, frame):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, request_stop)
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from jingyan_library import LibraryError, PersonalLibrary

    try:
        request = json.loads(sys.stdin.buffer.read(1048577))
        if (not isinstance(request, dict) or type(request.get("version")) is not int
                or request["version"] != 1 or not Path(request["home"]).is_absolute()
                or not isinstance(request["arguments"], dict)):
            raise ValueError()
        library = PersonalLibrary(Path(request["home"]), cancelled=lambda: stopping)
        result = library.dispatch(request["operation"], request["arguments"])
        response = dict(version=1, ok=True, result=result)
    except LibraryError as error:
        response = dict(version=1, ok=False, error=dict(code=error.code, message=str(error)))
    except Exception:
        response = dict(version=1, ok=False, error=dict(code="invalid_request", message="Invalid request."))
    print(json.dumps(response, ensure_ascii=True))


if __name__ == "__main__":
    main()
