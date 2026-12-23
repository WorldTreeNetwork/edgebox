"""Regression checks for the public compatibility endpoint."""

import io
import runpy
from pathlib import Path
from unittest.mock import Mock, patch

serve = Path(__file__).resolve().parents[1] / "serve"
stream_blob = runpy.run_path(str(serve / "image-http"))["stream_blob"]
unit = (serve / "edgebox-image-http.service").read_text()
assert "ExecStart=/usr/bin/python3 /usr/local/libexec/edgebox-image-http\n" in unit
assert "ReadWritePaths=/var/lib/mjolnir/edgebox-image\n" in unit

for method in ("HEAD", "GET"):
    handler = Mock(command=method, wfile=io.BytesIO())
    upstream = io.BytesIO(b"payload")
    upstream.headers = {"Content-Length": "7"}
    with patch.dict(stream_blob.__globals__, urlopen=Mock(return_value=upstream)):
        stream_blob(handler, "a" * 44, "test.img.xz", "application/octet-stream")
        request = stream_blob.__globals__["urlopen"].call_args.args[0]
        assert request.get_method() == method
    handler.send_response.assert_called_once_with(200)
    handler.send_header.assert_any_call("content-length", "7")
    assert handler.wfile.getvalue() == (b"payload" if method == "GET" else b"")
