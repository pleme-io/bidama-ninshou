# bidama-ninshou

ninshou (認証): authentication — a person enters with a passkey, is invited, adds and removes devices, and recovers a lost one; no password anywhere

ninshou (認証): a blue bidama: authentication — a person enters with a passkey, is invited, adds and removes devices, and recovers a lost one; no password anywhere

## Use

In a project's Bluefile:

```
source("bidama-ninshou", "github:pleme-io/bidama-ninshou", "bidamas")
```

Then run `blue lock .` and load it from a `.b` file:

```
use("ninshou", ...)
```

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/ninshou/ninshou.b
```

`nix flake update blue` takes a new blue.

## Regenerate

The locks and the catalogue are generated, never edited:

```
blue lock . bidamas/*/
nix flake lock
nix run .#regen
```

`bidamas/`, `heni/`, `gen/test-beside.baseline`, `Bluefile.lock` and `flake.lock` belong to this repository; every other file is rendered by repo-forge from this repository's `(defrepo bidama-ninshou ...)` row in pleme-io/repo-forge `repos.lisp`; `repo-forge check --catalog repos.lisp --only bidama-ninshou` says where it drifted.

## History

Split from pleme-io/blue's `bidamas/ninshou` with its history.
