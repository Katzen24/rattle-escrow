# rattle-escrow

A peer-to-peer escrow written in [Rattle](https://github.com/anthropics/rattle), the Rust-like language with machine-checked contracts that Anthropic published as a research preview on December 17, 2026. A buyer locks funds in a vault. The funds go to the seller when the buyer confirms delivery, go back to the buyer if the deal is cancelled, and an arbiter decides when the two sides disagree.

The behaviour is specified as a pure function in AnTT, Rattle's proof language. The compiler proves that the Rattle code follows that function, and a second proof covers the property an escrow lives or dies by: **over any list of requests, of any length, sent by anyone, the vault pays out at most once.** The program is a static Linux binary of 194 KB that runs in an empty Docker image, so it works on Windows with Docker Desktop and nothing else installed.

![State machine of the escrow](docs/img/01-state-machine.png)

## Why this project

- Can the same funds be released twice, or released and then refunded?
- Does any sequence of requests create or destroy money?
- Who can move the money in each state, and can the destination be swapped?
- After a deal closes, can anything change it?

A test suite answers these for the sequences someone thought of. Here the first, second and fourth are theorems about every sequence, and the third is a theorem about every request. The code is proved to follow the same specification that they are about.

## What is proved and what is tested

This is the part to read before trusting anything.

![What checks what](docs/img/02-what-checks-what.png)

| Claim | How it is backed |
|---|---|
| At most one payout, for any list of requests | Proved, `never_twice` |
| Balances plus vault stay constant, for any list of requests | Proved, `supply_stays` |
| A completed or cancelled deal never changes again | Proved, `closed_is_final` |
| Only the buyer, or the arbiter in a dispute, can release, and only to the seller | Proved, `release_needs_authority` |
| A refund goes only to the buyer, with the right signer for the state | Proved, `refund_needs_authority` |
| Every function in `escrow/src/lib.rt` meets its contract, never panics and always terminates | Proved by Rattle's compiler, 20 `ensures` clauses |
| The executable has no undefined behaviour | Proved, down to machine code |
| The walkthrough and the tests call the escrow as they claim | Not proved. They are ordinary code without contracts, so read them |
| The executable agrees with the specification | Also tested: 1,350 executions replayed on the specification inside AnTT, and all 456,976 sequences of four requests drawn from 26 different ones |

A contract ties each function to the specification, such as

```rattle
pub fn execute(ledger: &mut Ledger, request: Request) -> Result<(), Error>
    ensures { specs.Applied ledger.old ledger.new result (specs.stepped ledger.old request) }
```

`Applied` says that an accepted request leaves exactly the ledger that `stepped` gives, and that a rejected one returns the same error and changes nothing. No proof uses an axiom.

What is left to trust is what Rattle itself trusts: the AnTT proof checker, the compiler's front end, its models of x86 and Linux, and the specification saying what was meant. Rattle's threat model lists known holes in these. The compiler was built from the official source at the pinned commit, up to stage 2 of its bootstrap. Stages 3 to 5, which check that the compiler reproduces itself, were not run.

## Results

| Measure | Value |
|---|---|
| Theorems and lemmas checked by AnTT | 27 declarations, 0 rejected, 0 holes |
| Time to check them from source, libraries included | about 2 s on 4 cores, once AnTT is built |
| Contracts proved by the compiler | 20 of 20, no axioms |
| Recorded executions that match the specification | 1,350 of 1,350 |
| Test checks | 25 of 25 pass |
| Request sequences searched exhaustively | 456,976 (475,254 executions, about 0.03 s) |
| Executable | 194 KB, static, no libc |

![Walkthrough of three deals](docs/img/03-walkthrough.png)

**Every attack fails before money moves.** Deal 2 sends ten bad requests to one escrow. The program compares the ledger before and after each one, and none changed it.

**The buyer cannot pull back a funded escrow alone.** Otherwise a buyer could receive the goods and take the money back. After funding, the exits are the buyer paying, the seller refunding, or the arbiter deciding.

**The compiler notices when the code breaks the rules.** Four bugs were planted in `escrow/src/lib.rt`, one at a time, and each was refused:

| Planted bug | What the compiler could not prove |
|---|---|
| Release allowed again after completion | The contract of `after_release` |
| Unsigned requests accepted | The contract of `execute` |
| Vault not emptied by a payout | The contract of `execute` |
| Deposit accepted with too low a balance | The contract of `debit`, and that `before - amount` doesn't underflow |

The same goes for the specification. Allowing a second release or a refund after completion there, letting the seller release, or crediting one unit too many breaks the proof of `release_edge`, `cancel_edge`, `release_needs_authority` or `credit_gives`.

## Screenshots

| Tests | Proof and replay |
|---|---|
| ![Test run](docs/img/04-tests.png) | ![Verification run](docs/img/05-verify.png) |

Below, the code was changed to allow a second release:

![A planted bug is refused by the compiler](docs/img/06-planted-bug.png)

## Quick start

With Docker. The commands are the same in PowerShell and in bash:

```
git clone https://github.com/Katzen24/rattle-escrow.git
cd rattle-escrow
docker compose up --build
```

That runs the walkthrough and then the tests. The image holds one file, `dist/rattle-escrow`, so it builds in seconds.

To check the theorems about the specification and replay the executions:

```
docker compose --profile verify run --rm --build verify
```

The first run downloads Rattle at a pinned commit and compiles AnTT from source, about 12 minutes and 5 GB of disk on 4 cores. After that the check itself takes seconds.

On x86-64 Linux or WSL2 the binary also runs directly: `chmod +x dist/rattle-escrow && dist/rattle-escrow`.

## Useful commands

| What | Command |
|---|---|
| Walkthrough of three deals | `docker compose run --rm walkthrough` |
| Tests | `docker compose run --rm tests` |
| Print the 1,350 executions as AnTT terms | `docker compose run --rm walkthrough conformance` |
| Check proofs and replay the executions | `docker compose --profile verify run --rm --build verify` |
| Build it a second way, without the full compiler | `docker compose --profile compile run --rm --build compile` |

The last one uses Rattle's bootstrap route, which needs only AnTT and skips the proofs. It writes `dist/rattle-escrow-unproved` and compares its 1,350 executions with those of the proved binary. It took 29 minutes on 4 cores with 16 GB of memory. Each job may use up to 4 GB, so lower `JOBS` on a smaller machine.

### Proving the code again

This needs the full Rattle compiler, on x86-64 Linux or WSL2. There is no official binary, and its documentation gives four to six hours to build it on 12 cores with 32 GB of memory.

```bash
git clone https://github.com/anthropics/rattle && cd rattle
git checkout 3237c1496bb7566637d2bacf51c67d8c984d4e56
(cd antt && rustup target add x86_64-unknown-linux-musl)
(cd rattle && ./bootstrap.sh)
cd ../rattle-escrow
RATTLE_SRC=../rattle WORK=build JOBS=4 bash scripts/prove.sh
```

With the compiler in place, `prove.sh` took 34 minutes on 4 cores. Nearly all of it is Rattle's standard library. `WORK` keeps the library, so a second run took two minutes and gave a binary with the same SHA-256.

![The proof steps and the hash of the executable](docs/img/07-prove.png)

## How the proof works

The compiler turns each contract into goals. Its default tactic proves most of them, and `escrow/proofs/Lib.antt` answers the five that it leaves. What remains is the specification: one function, `stepped`, that takes a ledger and a request and gives the next ledger or an error. Everything else is about repeating it.

1. **Every accepted request follows an edge of the state machine** (`follows_an_edge`), by cases on the status and the action.
2. **Moving funds along an edge conserves them** (`moves_conserve`). A deposit takes from the buyer what the vault gains, and a payout gives exactly what the vault held.
3. **A payout uses up the deal.** `open_deals` is 1 while a deal is live and 0 once it is closed. Each payout lowers it, and no edge raises it (`paying_closes`).
4. **Induction over the list of requests** gives `never_twice`, `supply_stays` and `closed_is_final`. Rejected requests leave the ledger as it was, so they add nothing.

The statement needs one assumption about where a run starts, `Backed`: the vault holds the agreed amount if the deal is funded or disputed, and nothing otherwise. `open` creates deals that way, and `a_step` proves that every request keeps it.

```
pub never_twice : (ledger : Ledger) (requests : List Request)
    → Backed ledger.deal
    → payouts ledger requests ≤ 1
```

## Architecture

```mermaid
flowchart LR
    source["escrow/src/lib.rt"] --> rattle["Rattle compiler"]
    programs["walkthrough, selftest, conformance, app"] --> rattle
    specs["escrow/specs/Lib.antt"] --> rattle
    proofs["escrow/proofs"] --> rattle
    rattle --> binary["dist/rattle-escrow"]
    binary --> table["1,350 recorded executions"]
    specs --> antt["AnTT"]
    proofs --> antt
    table --> antt
    antt --> verdict["accepted or rejected"]
```

```
.
├── escrow/
│   ├── src/lib.rt              the escrow in Rattle, with its contracts
│   ├── specs/Lib.antt          the specification that contracts and proofs share
│   ├── proofs/Safety.antt      the theorems about the specification
│   ├── proofs/Lib.antt         the goals that the default tactic leaves
│   ├── proofs/Invariants.antt  the loop invariant of execute_all
│   └── BUILD.bazel             for Rattle's full compiler
├── walkthrough/src/lib.rt      three deals, printed step by step
├── selftest/src/lib.rt         scenarios, attacks and the exhaustive search
├── conformance/src/lib.rt      prints 1,350 executions as AnTT terms
├── app/src/main.rt             picks one of those three by its argument
├── model/
│   ├── types/src/Lib.antt      the Rattle types as AnTT sees them, written by hand
│   └── src/Conformance.antt    replays a recorded execution on the specification
├── scripts/                    prove.sh, verify.sh, check-model.sh, compile.sh, build-antt.sh
├── dist/                       the prebuilt binary and its SHA-256
├── docs/img/
├── Dockerfile
└── docker-compose.yml
```

## Compared with the Rust version

This follows the behaviour of a Solana-style escrow written in plain Rust: the same five states, the same signers for each action, and the same order of checks. It leaves out what belongs to the Solana account model: borsh encoding, derived addresses, owner checks and 32-byte keys. An account here is an index into a list of balances, and a signature is a flag on the request.

## Design decisions and trade-offs

**A prebuilt binary in the repository.** Nobody should wait for a language bootstrap to see a demo. The cost is a binary in git, so its hash is next to it and `prove.sh` makes it again from the source.

**The specification is a function, not a list of properties.** The program can be compared with it case by case, and the properties are proved once, on the function. The cost is that the specification is about as long as the code.

**The vault is a field, though the status determines it.** That makes `Backed` something to prove instead of something true by definition.

**Exact, single deposit.** Partial funding would need a running total and more states.

## Limitations

- The theorem about the executable is that it has no undefined behaviour. The contracts of the escrow are proved in the code that it was compiled from, but `main` only prints, so it promises nothing about its output.
- Proving the code again takes a compiler that takes hours to build. The Docker `verify` service checks the theorems about the specification and the replay, not the contracts in the source.
- `model/types/src/Lib.antt` mirrors the Rattle types by hand, for the Docker check. The compiler generates its own.
- `UnknownAccount`, the error for an index outside the ledger, has no test and does not appear among the recorded executions.
- The proofs trust AnTT's kernel, including its built-in arithmetic on natural numbers.
- One deal per ledger, no deadlines, no fees, no tokens.
- Signatures are simulated.
- Rattle is an unmaintained research preview. Its README says that Rattle and AnTT both have known holes and should not be used in production, so treat this as a study, not as something to hold real money.
- x86-64 only, on a processor with AVX2. Nearly every one since 2013 has it. ARM machines have to emulate it, and an emulator without AVX2 may not run the program.

## Environment variables

The walkthrough and the tests need none. These are for the scripts:

| Variable | Used by | Default |
|---|---|---|
| `JOBS` | `compile.sh` and `prove.sh`, number of processes or threads | `3` in Docker, `4` for `prove.sh` |
| `RATTLE` | `prove.sh`, the full compiler | `$RATTLE_SRC/rattle/build/rattle` |
| `RATTLE_SRC` | the scripts, checkout of the Rattle repository | set in the image |
| `ANTT` | `check-model.sh`, path of the AnTT executable | `antt` on the `PATH` |
| `WORK` | `compile.sh` and `prove.sh`, folder that keeps finished steps so a stopped run resumes | a temporary folder |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `no matching manifest` or `exec format error` | ARM host | Set `DOCKER_DEFAULT_PLATFORM=linux/amd64` |
| `docker compose` cannot reach the daemon on Windows | Docker Desktop is closed or not using WSL2 | Start it and enable the WSL2 engine |
| `sha256sum: WARNING` in `verify` | The binary was changed or converted by git | `git checkout -- dist`, keeping `.gitattributes` |
| `compile` is killed | Not enough memory | Raise Docker Desktop's limit or run with `JOBS=1` |
