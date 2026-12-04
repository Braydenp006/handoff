# tool.sh

`tool.sh` is a small text pipeline: it reads a source file, runs a no-op
transform over its lines, and writes the result somewhere else. It is meant as
a skeleton to copy when you need a script that does a bit more.

## Usage

Run it from the repository root with bash:

    bash tool.sh

It needs a source file to read and a place to write the result, and it exits
with a message on stderr when one of them is missing.

## License

MIT. See `LICENSE` for the full text.
