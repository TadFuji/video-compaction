# Security Policy

## Supported Versions

| Version | Supported |
| :--- | :---: |
| `1.0.x` (`main`) | Yes |

## Reporting a Vulnerability

If you discover a security issue (for example, filter-graph injection, unsafe file handling, or unintended data loss), please **do not** open a public issue with exploit details.

Instead, please report it privately via GitHub Security Advisories:
- Go to the **Security** tab of `TadFuji/video-compaction` and click **Report a vulnerability**.

We aim to acknowledge reports within 72 hours and provide a fix or mitigation plan promptly.

## Security Design Principles

- **No Shell Invocation**: `ProcessRunner` executes `ffmpeg` and `ffprobe` directly via `Foundation.Process` with explicit argument arrays (`executableURL` + `arguments`), never `/bin/sh -c`.
- **Filter String Escaping**: Paths passed into `libvmaf` filter expressions are escaped via `ToolLocator.escapeFilterValue(_:)`.
- **Non-Destructive Output**: Input files are opened read-only by `ffmpeg` and never overwritten or removed; output files are staged in a private temporary directory and validated before moving to the destination.
