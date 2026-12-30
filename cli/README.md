# Trako CLI

Command-line interface for Trako expense management, built with [Typer](https://typer.tiangolo.com/) and [Rich](https://rich.readthedocs.io/).

## Installation

### Download Binary (no Python needed)

Grab the latest binary for your OS from [GitHub Releases](https://github.com/SouravDas25/Trako/releases/latest).

**Windows:**
```powershell
# Move the downloaded binary to a folder in your PATH
mkdir $env:USERPROFILE\trako
move $env:USERPROFILE\Downloads\trako-windows-x86_64.exe $env:USERPROFILE\trako\trako.exe
# Add to PATH (run once)
[Environment]::SetEnvironmentVariable("Path", $env:Path + ";$env:USERPROFILE\trako", "User")
# Restart terminal, then:
trako --help
```

**Linux:**
```bash
curl -L https://github.com/SouravDas25/Trako/releases/latest/download/trako-linux-x86_64 -o trako
chmod +x trako
mkdir -p ~/.local/bin && mv trako ~/.local/bin/
trako --help
```

**macOS (Intel):**
```bash
curl -L https://github.com/SouravDas25/Trako/releases/latest/download/trako-macos-x86_64 -o trako
chmod +x trako
mkdir -p ~/.local/bin && mv trako ~/.local/bin/
trako --help
```

The file for macOS is added to a release some minutes after the others. If it is missing, take it from an
[older release](https://github.com/SouravDas25/Trako/releases). There is no binary for Apple Silicon (M1 and later):
[install from source](#install-from-source-requires-python-310) there.

If the shell does not find `trako`, add `~/.local/bin` to your `PATH`. In a folder that only root can write to, such as
`/usr/local/bin`, the binary cannot update itself.

Once installed, the binary updates itself — see [Updating](#updating).

### Install from Source (requires Python 3.10+)

```bash
pip install ./sdk
pip install ./cli
trako --help
```

## Quick Start

```bash
trako auth login                          # Login with a Trako password
trako auth login --sso                    # Or on the sign-in page, see Logging In
trako account list                        # List accounts
trako transaction add-expense --name "Lunch" --amount 50 --currency INR \
  --account-name Cash --category-name FOOD
trako budget view                         # View budget
trako db seed                             # Seed sample data
```

All commands follow the pattern: `trako <group> <command> [options]`

## Logging In

`trako auth login` asks for your Trako username and password.

`trako auth login --sso` logs in on the sign-in page of the server, if it has one (see
[external login](../docs/external-auth.md)). It opens your browser and waits until you are done.

### Without a browser: containers, servers and AI agents

When there is no browser, `--sso` prints a link instead. No command waits for input:

1. Start the login. Linux without a display is noticed by itself; elsewhere add `--no-browser`.

   ```bash
   trako auth login --sso --no-browser
   ```

2. Open the link on any device, for example your phone, and log in there. The browser then goes to an address
   that starts with `http://127.0.0.1:43823/`. That page cannot be shown, which is expected.

3. Copy the full address and finish the login within 5 minutes, in quotes:

   ```bash
   trako auth finish-login "http://127.0.0.1:43823/oauth2redirect?code=...&state=..."
   ```

An agent can run both commands itself: it shows you the link, and you give it the address. The address works once,
and only on the computer that started the login.

**How long it lasts:** the CLI renews the login by itself, also when several commands run at the same time. The auth
server decides when it ends for good. The login is stored in `~/.tracko-cli.json`, so keep that file when a container is
replaced. Do not copy it to a second one: the auth server ends a login that is used in two places.

An agent acts as you, with everything you may do in Trako. `trako auth logout` ends its login on the auth server too.

### Certificates

The CLI only talks to an `https` server whose certificate it can check. If your server uses a certificate of its own, set
`SSL_CERT_FILE` to a file with that certificate:

```bash
SSL_CERT_FILE=/path/to/certificate.pem trako account list
```

## Command Groups

| Group | Description | Key Commands |
|-------|-------------|--------------|
| `auth` | Authentication | `login`, `finish-login`, `logout` |
| `account` | Bank accounts & balances | `list`, `add`, `balances`, `summary`, `transactions` |
| `transaction` | Expenses, income & transfers | `add-expense`, `add-income`, `add-transfer`, `list`, `search`, `import-csv`, `summary` |
| `budget` | Zero-based budgeting | `view`, `current`, `allocate`, `available` |
| `category` | Expense/income categories | `list`, `add`, `update`, `delete` |
| `contact` | People for splits | `list`, `add`, `update`, `delete` |
| `split` | Split expenses with contacts | `create`, `settle`, `unsettle`, `unsettled` |
| `stats` | Spending analytics | `summary`, `category-summary` |
| `currency` | Multi-currency management | `list`, `add`, `update`, `delete` |
| `exchange` | Live exchange rates | `get` |
| `user` | User management | `me`, `list`, `get`, `upsert` |
| `config` | CLI profiles | `list`, `show`, `use`, `set` |
| `store` | Key-value JSON storage | `list`, `get`, `create`, `update`, `delete` |
| `db` | Database operations | `seed` |
| `update` | Self-update the binary | `check`, `apply`, `enable`, `disable` |
| `health` | API health check | `check` |

Use `trako <group> --help` for full details on any group.

## Common Workflows

### Daily Usage

```bash
trako budget view                         # Check budget
trako transaction add-expense --name "Coffee" --amount 50 --currency INR \
  --account-name Cash --category-name FOOD
trako account balances                    # Check balances
trako transaction list                    # Review transactions
```

### Monthly Review

```bash
trako budget view --month 3 --year 2026
trako stats summary --range monthly --type DEBIT
trako stats category-summary --category-id 1 --range monthly --type DEBIT
```

### Transfers & Splits

```bash
trako transaction add-transfer \
  --from-account-id 1 --to-account-id 2 \
  --amount 100 --currency INR --name "Savings transfer"

# USER_ID is the "id" from: trako user me --raw
trako split create \
  --transaction-id 1 --user-id USER_ID --contact-id 1 --amount 50
trako split create \
  --transaction-id 1 --user-id USER_ID --contact-id 2 \
  --weight 1 --total-weight 4             # 1 of 4 parts of the transaction
trako split unsettled                     # View unsettled splits
trako split settle 1                      # Mark as settled
```

### CSV Import

```bash
trako transaction csv-template            # Print expected format
trako transaction import-csv --file data.csv
```

### Setup New Environment

```bash
trako auth login
trako db seed                             # Seed sample data
trako db seed --dry-run                   # Preview without creating
trako account list                        # Verify
```

## Global Options

- `--raw` on any command for JSON output: `trako account list --raw`
- `--help` on any command for usage details: `trako transaction add-expense --help`

## Configuration

Profiles are stored in `~/.tracko-cli.json`:

```json
{
  "active_profile": "default",
  "profiles": {
    "default": { "base_url": "http://localhost:8080" },
    "production": { "base_url": "https://trako.example.com" }
  }
}
```

```bash
trako config list                         # List profiles
trako config use production               # Switch profile
trako config set --base-url <url>         # Update URL
```

## Updating

The standalone binary keeps itself up to date. At most once a day, after a command, it looks for a new
[release](https://github.com/SouravDas25/Trako/releases/latest) and installs it. The next command uses the new version.

- The new version is only installed if it matches the checksum of the release and starts on your computer. If
  anything goes wrong, the old one stays.
- It waits until no other `trako` command is running, because replacing the binary would break them. If that takes too
  long, it tries again an hour later.
- Messages about updates go to **stderr**, so they never end up in `--raw` or piped output. The exit code is the one
  of your command.
- You need permission to write to the folder of the binary. If you have none, for example in `/usr/local/bin`, you are
  told about new versions instead. Install them with `sudo trako update apply`, or move the binary to `~/.local/bin`.

```bash
trako update                              # Show current vs. latest version
trako update check                        # Exit non-zero if an update is available
trako update apply                        # Install the latest release now

trako update enable --no-auto-update      # Only tell about new versions
trako update enable                       # Install them automatically again
trako update disable                      # Do neither
```

The settings are stored in `~/.tracko-cli.json` as `auto_update_check` and `auto_update`.

A source or `pip` install does not update itself. Use `pip` for that.

**To take back a bad release,** delete it on GitHub. The one before it is then the latest, and every binary that updates
itself goes back to it within a day.

## Troubleshooting

| Problem | Fix |
|---------|-----|
| Not logged in | `trako auth login`, or `trako auth login --sso` |
| "This server has no password login" | `trako auth login --sso` |
| "No secure connection" | See [Certificates](#certificates) |
| Wrong backend URL | `trako config set --base-url http://localhost:8080` |
| Need different environment | `trako config use <profile>` |
| Backend not running | Start with `task start` from project root |
| `update apply` says "packaged binary only" | You have a source/`pip` install — update with `pip` instead |
| Updates are not wanted | `trako update disable` |

## Development

```
cli/
├── main.py              # Typer app with command groups
├── commands/            # Command modules (*_new.py = Typer, *.py = deprecated argparse)
├── core/
│   ├── api.py          # API client wrapper
│   ├── config.py       # Profile management
│   ├── sso.py          # Login through the external auth server
│   ├── tls.py          # Certificate checks
│   └── output.py       # Rich output helpers
└── utils/
    ├── prompts.py      # Interactive prompts
    └── dates.py        # Date parsing
```

### Adding a New Command Group

1. Create `commands/mycommand_new.py`
2. Define Typer app: `app = typer.Typer(help="...")`
3. Add commands with `@app.command()`
4. Register in `main.py`: `app.add_typer(mycommand_new.app, name="mycommand")`
