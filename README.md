# Radarr Tag Querier

This script fetches movies from a Radarr instance and lists those **without tags starting with a specified tag prefix**. It supports multiple Radarr instances and optional filtering by paths defined in the `.env` file. **An `.env` file is required**, and you can copy the provided `.env.template` and adjust it according to your Radarr setup.

## Features

- Select Radarr instance interactively.
- Filter movies based on tag prefix.
- Optionally filter movies by paths (`--paths` / `-x`) defined per instance in `.env`.
- Output results as a nicely formatted table in the console.
- Export results to CSV with instance and tag prefix included in the filename.

## Usage

```bash
./radarr_tag_querier.sh --prefix=<TAG_PREFIX> [--paths] [--output=<FILE>]
```

### Options

- `--prefix, -p`      **Required**. Tag prefix to filter.
- `--output, -o`      Optional. Output CSV file path.
- `--paths, -x`       Optional. Filter movies to PATH_TO_INCLUDE from `.env`.
- `--help, -h`        Show this help message.

## Prerequisites

- Bash environment (runs on older bash < 4)
- `jq` (tested on jq 1.5)
- `curl`

## Environment Setup

1. Copy `.env.template` to `.env`:
   ```bash
   cp .env.template .env
   ```
2. Adjust URLs, API keys, and path filters for your Radarr instances.

## Tested Environment

This script has been **tested only** on the following system: QNAP TVS-h1288X, firmware QuTS hero h5.2.7.3297. It will most likely also work on other systems, since it is Bash < 4 compatible.

## License

MIT
