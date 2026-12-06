# appctl

`appctl` runs a handful of facet jobs. It reads its settings from a flag, the
environment, a config file or its built-in values, whichever says anything
first.

## Install

Nothing to install: `bin/appctl` is a bash script and the `lib/` directory next
to it is all it needs. Put the directory on your `PATH` or call it by path.

```sh
bash bin/appctl --dry-run
```

## Usage

```
bash bin/appctl [options]
```

`--dry-run` prints the settings appctl would use and stops, which is the
quickest way to see what a change to your environment or config file did.

## Configuration

`README.old` lists the settings and their defaults; read that.

## Contributing

Send patches to the maintainer. Keep them small, and run `bash bin/appctl
--dry-run` before and after so the resolved settings are visible in the mail.

## License

MIT.
