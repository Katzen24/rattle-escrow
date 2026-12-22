# rattle-escrow

A peer-to-peer escrow written in [Rattle](https://github.com/anthropics/rattle), the Rust-like language with machine-checked contracts that Anthropic published as a research preview on December 17, 2026. A buyer locks funds in a vault. The funds go to the seller when the buyer confirms delivery, go back to the buyer if the deal is cancelled, and an arbiter decides when the two sides disagree.

The behaviour is specified as a pure function in AnTT, Rattle's proof language, and a proof covers the property an escrow lives or dies by: **over any list of requests, of any length, sent by anyone, the vault pays out at most once.** The proof is about the specification. That the program follows it is tested, not proved, and the table below draws the line. The program is a static Linux binary that runs in an empty Docker image, so it works on Windows with Docker Desktop and nothing else installed.

![State machine of the escrow](docs/img/01-state-machine.png)

## Why this project

- Can the same funds be released twice, or released and then refunded?
- Does any sequence of requests create or destroy money?
- Who can move the money in each state, and can the destination be swapped?
- After a deal closes, can anything change it?

A test suite answers these for the sequences someone thought of. Here the first, second and fourth are theorems about every sequence, and the third is a theorem about every request.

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
| The executable follows the specification | **Tested, not proved**: 1,350 executions replayed on the specification inside AnTT |
| The executable never pays twice | **Tested, not proved**: all 456,976 sequences of four requests, drawn from 26 different ones |

The proofs are about the specification in `escrow/specs/Lib.antt`. The Rattle source carries contracts that tie each function to it, such as

```rattle
pub fn execute(ledger: &mut Ledger, request: Request) -> Result<(), Error>
    ensures { specs.Applied ledger.old ledger.new result (specs.stepped ledger.old request) }
```

**Those contracts have not been discharged.** That takes Rattle's full compiler, which has no official binary and whose documented build is four to six hours on 12 cores with 32 GB of memory. This binary was built by Rattle's bootstrap route instead: the reference front end, which ignores contracts and borrow checking, followed by a small backend with a proof of its own. The replay is what covers the gap between source and specification, and it is evidence, not a theorem.

## Results

| Measure | Value |
|---|---|
| Theorems and lemmas checked by AnTT | 26 declarations, 0 rejected, 0 holes |
| Time to check them from source, libraries included | about 2 s on 4 cores, once AnTT is built |
| Recorded executions that match the specification | 1,350 of 1,350 |
| Test checks | 25 of 25 pass |
| Request sequences searched exhaustively | 456,976 (475,254 executions, about 1.2 s) |
| Executable | 1.2 MB in a 1.5 MB image, static, no libc |

![Walkthrough of three deals](docs/img/03-walkthrough.png)

**Every attack fails before money moves.** Deal 2 sends ten bad requests to one escrow. The program compares the ledger before and after each one, and none changed it.

**The buyer cannot pull back a funded escrow alone.** Otherwise a buyer could receive the goods and take the money back. After funding, the exits are the buyer paying, the seller refunding, or the arbiter deciding.

**The proof notices when the rules are broken.** Four bugs were planted in the specification, one at a time, and AnTT refused the proof each time:

| Planted bug | First lemma that fails |
|---|---|
| Release allowed again after completion | `release_edge` |
| Refund allowed after completion | `cancel_edge` |
| Seller may release to itself | `release_needs_authority` |
| Payout credits one unit too many | `credit_gives` |

## Screenshots

| Tests | Proof and replay |
|---|---|
| ![Test run](docs/img/04-tests.png) | ![Verification run](docs/img/05-verify.png) |

Below, the specification was changed to allow a second release:

![A planted bug is refused by the proof checker](docs/img/06-planted-bug.png)

## Quick start

With Docker. The commands are the same in PowerShell and in bash:

```
git clone https://github.com/Katzen24/rattle-escrow.git
cd rattle-escrow
docker compose up --build
```

That runs the walkthrough and then the tests. The image holds one file, `dist/rattle-escrow`, so it builds in seconds.

To check the proofs yourself:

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
| Rebuild the binary from the Rattle source | `docker compose --profile compile run --rm --build compile` |

The rebuild compiles Rattle's standard library through AnTT. It took 29 minutes on 4 cores with 16 GB of memory, without network access, and gave the same SHA-256 as the binary in `dist/`. Each job may use up to 4 GB, so lower `JOBS` on a smaller machine. A build that stops halfway resumes as long as no `.rt` file changed.

## How the proof works

The specification is one function, `stepped`, that takes a ledger and a request and gives the next ledger or an error. Everything else is about repeating it.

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
    source["escrow/src/lib.rt"] --> stage0["Rattle stage 0"]
    programs["walkthrough, selftest, conformance, app"] --> stage0
    stage0 --> binary["dist/rattle-escrow"]
    binary --> table["1,350 recorded executions"]
    specs["escrow/specs/Lib.antt"] --> antt["AnTT"]
    proofs["escrow/proofs/Safety.antt"] --> antt
    table --> antt
    antt --> verdict["accepted or rejected"]
```

```
.
├── escrow/
│   ├── src/lib.rt              the escrow in Rattle, with its contracts
│   ├── specs/Lib.antt          the specification that contracts and proofs share
│   ├── proofs/Safety.antt      the theorems
│   └── BUILD.bazel             for Rattle's full compiler
├── walkthrough/src/lib.rt      three deals, printed step by step
├── selftest/src/lib.rt         scenarios, attacks and the exhaustive search
├── conformance/src/lib.rt      prints 1,350 executions as AnTT terms
├── app/src/main.rt             picks one of those three by its argument
├── model/
│   ├── types/src/Lib.antt      the Rattle types as AnTT sees them, written by hand
│   └── src/Conformance.antt    replays a recorded execution on the specification
├── scripts/                    check-model.sh, verify.sh, compile.sh, build-antt.sh
├── dist/                       the prebuilt binary and its SHA-256
├── docs/img/
├── Dockerfile
└── docker-compose.yml
```

## Compared with the Rust version

This follows the behaviour of a Solana-style escrow written in plain Rust: the same five states, the same signers for each action, and the same order of checks. It leaves out what belongs to the Solana account model: borsh encoding, derived addresses, owner checks and 32-byte keys. An account here is an index into a list of balances, and a signature is a flag on the request.

## Design decisions and trade-offs

**A prebuilt binary in the repository.** Nobody should wait for a language bootstrap to see a demo. The cost is a binary in git, so its hash is next to it and `compile` rebuilds it.

**The specification is a function, not a list of properties.** The program can be compared with it case by case, and the properties are proved once, on the function. The cost is that the specification is about as long as the code.

**The vault is a field, though the status determines it.** That makes `Backed` something to prove instead of something true by definition.

**Exact, single deposit.** Partial funding would need a running total and more states.

## Limitations

- The contracts in the Rattle source are not proved, as explained above.
- `model/types/src/Lib.antt` mirrors the Rattle types by hand. The full compiler would generate it.
- `UnknownAccount`, the error for an index outside the ledger, has no test and does not appear among the recorded executions.
- The proofs trust AnTT's kernel, including its built-in arithmetic on natural numbers.
- One deal per ledger, no deadlines, no fees, no tokens.
- Signatures are simulated.
- Rattle is an unmaintained research preview. Its README says that Rattle and AnTT both have known holes and should not be used in production, and that builds which skip the proofs, like this binary, have no guarantees even for safe code.
- x86-64 only. On ARM machines Docker has to emulate it.

## Environment variables

The walkthrough and the tests need none. These are for the scripts:

| Variable | Used by | Default |
|---|---|---|
| `JOBS` | `compile`, number of parallel processes | `3` in Docker |
| `RATTLE_SRC` | `check-model.sh` and `compile.sh`, checkout of the Rattle repository | set in the image |
| `ANTT` | `check-model.sh`, path of the AnTT executable | `antt` on the `PATH` |
| `WORK` | `compile.sh`, folder that keeps finished steps so a stopped build resumes | a temporary folder |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `no matching manifest` or `exec format error` | ARM host | Set `DOCKER_DEFAULT_PLATFORM=linux/amd64` |
| `docker compose` cannot reach the daemon on Windows | Docker Desktop is closed or not using WSL2 | Start it and enable the WSL2 engine |
| `sha256sum: WARNING` in `verify` | The binary was changed or converted by git | `git checkout -- dist`, keeping `.gitattributes` |
| `compile` is killed | Not enough memory | Raise Docker Desktop's limit or run with `JOBS=1` |
