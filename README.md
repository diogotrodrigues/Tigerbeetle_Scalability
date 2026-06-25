# TigerBeetle Scalability Analysis

A performance study of [TigerBeetle](https://tigerbeetle.com/), a high-performance financial transactions database written in Zig, focused on understanding how its throughput scales under different infrastructure and configuration choices. The project applies two classical performance modeling techniques: the **Universal Scalability Law (USL)** for replica scaling, and a **2^(7-4) fractional factorial design** for identifying which configuration parameters have the most impact on throughput.

Conducted as part of the Cloud Computing / ESLE course at IST (Instituto Superior Técnico), Group 2.

## Tech Stack

| Layer | Tools |
|---|---|
| Database | TigerBeetle (Zig) |
| Cloud | Google Cloud Platform (N2/N4 VMs, `gcloud` CLI) |
| Storage | RAID 0 (2-disk and 4-disk via `mdadm`), 64 GiB RAM disk (`tmpfs`) |
| Statistical modeling | R (`usl` package), Python (`scipy.optimize`) |
| Data analysis | Python (`pandas`, `numpy`, `matplotlib`) |
| Scripting | Bash |

## Features

- **Replica scaling benchmark** — runs TigerBeetle clusters from 1 to 6 replicas and measures throughput and latency at each point.
- **USL fitting** — fits the Universal Scalability Law model (λ, σ, κ) to the replica scaling data, quantifying the contention and coherency penalties of adding replicas.
- **Fractional factorial experiment** — a 2^(7-4) design with 8 treatment combinations and 3 replications per combination, covering 7 factors (3 main effects + 4 aliased two-way and three-way interactions).
- **Effect decomposition** — computes sum of squares (SST, SS per factor, SSE), effect sizes, and the proportion of total variation explained by each factor.
- **Multi-storage comparison** — experiments run across three storage backends (HDD, 2-disk RAID 0 SSD, 4-disk RAID 0 SSD, and RAM disk) to isolate I/O effects.
- **Automated GCP deployment** — shell scripts handle the full lifecycle: build, deploy binary to VMs, set up storage, format replicas, start cluster, benchmark, and collect results.
- **Core family comparison** — separate scripts benchmark N1, N2, and N4 GCP machine families to study the effect of CPU generation and clock speed.

## Architecture / How It Works

### Experiment 1: Replica Scaling (USL)

`scripts/num_replicas_benchmark.sh` formats and starts TigerBeetle clusters of varying replica counts (1–6) on localhost, runs the built-in `tigerbeetle benchmark` command (100k accounts, configurable transfer count, zipfian distribution), and writes raw results to `replica_scaling_results_summary.txt`.

Two tools then model the data:
- `tigerbeetle_usl_analysis.R` uses R's `usl` package to fit the USL model X(N) = λN / (1 + σ(N−1) + κN(N−1)) and a log-log regression for latency growth.
- `scripts/usl_plotting.py` does the same fit in Python with `scipy.optimize.curve_fit` and produces a plot of actual vs predicted throughput alongside p50/p99 latency trends.

### Experiment 2: Fractional Factorial Design (2^(7-4))

**Design:** 7 factors, 8 runs (2^(7-4) resolution IV design), 3 replications per run — 24 observations total.

| Factor | Parameter | Low (−1) | High (+1) |
|---|---|---|---|
| A | IOPS limit | 180,000 | 360,000 |
| B | Grid cache size | 1 GiB | 24 GiB |
| C | Compaction frequency | 32 | 128 |
| D | IO max write | aliased to A×B | |
| E | WAL size | aliased to A×C | |
| F | Prepare pipeline size | aliased to B×C | |
| G | — | aliased to A×B×C | |

`ExperimentsAnalysis.py` computes:
1. Effect contrasts from the design matrix.
2. Model coefficients (q-factors) and sum of squares per factor (SS = 2^k × r × q²).
3. Total SS from all individual observations.
4. SSE as the residual between predicted and observed values.
5. Effect proportions (SS_factor / SS_total) to rank factor importance.

The GCP deployment scripts (`replicasDeployment.sh`, `coreFamilyScalability.sh`, `N2.sh`) handle the multi-VM setup: they build TigerBeetle locally with `zig build -Drelease -Dtarget=x86_64-linux`, copy the binary to each VM via `gcloud compute scp`, configure the storage backend (RAID 0 or RAM disk), format TigerBeetle data files, start the 3-replica cluster, and run the benchmark, all in one script invocation.

## Results

### Fractional Factorial (SSD RAID 0)

Mean throughput: **178,335 tx/s** — R² = 0.994

| Factor | Effect | % of Variation |
|---|---|---|
| C — Compaction Frequency | +20,023 tx/s | **50.9%** |
| A — IOPS | +15,504 tx/s | 30.5% |
| B — Grid Cache Size | +11,212 tx/s | 15.9% |
| D — A×B interaction | −3,532 tx/s | 1.6% |
| E, F, G — remaining interactions | < ±2,000 tx/s | < 0.5% each |
| Error | — | 0.6% |

### Fractional Factorial (HDD baseline)

Mean throughput: **121,273 tx/s** — R² = 0.989. Compaction Frequency remains dominant (65.4%), followed by Grid Cache Size (30.9%).

### Storage Backend Comparison (3-replica cluster, N2 VMs)

| Storage | Throughput |
|---|---|
| HDD | ~121,000 tx/s |
| 2-disk RAID 0 SSD | ~178,000 tx/s |
| 64 GiB RAM disk | ~235,000 tx/s |

## Getting Started

### Prerequisites

- [Zig](https://ziglang.org/) (for building TigerBeetle)
- Python 3 with `pandas`, `numpy`, `matplotlib`, `scipy`
- R with the `usl` package (`install.packages("usl")`)
- `gcloud` CLI (only for GCP deployment scripts)

### Local Replica Scaling Benchmark

```bash
# Build TigerBeetle
zig build -Drelease

# Run the replica scaling benchmark (outputs replica_scaling_results_summary.txt)
chmod +x scripts/num_replicas_benchmark.sh
./scripts/num_replicas_benchmark.sh
```

### Analyzing Results

```bash
# USL analysis in R
Rscript tigerbeetle_usl_analysis.R

# USL analysis and plot in Python
python3 scripts/usl_plotting.py

# Factorial design analysis (expects experimentsSSD.txt with 8 lines, 3 values each)
python3 ExperimentsAnalysis.py --input experimentsSSD.txt

# Core family bar chart
python3 coreAnalysis.py
```

### GCP Deployment (3-replica cluster)

The deployment scripts require existing GCP VMs and SSH access via `gcloud`. Update the `INSTANCE_NAMES`, `INSTANCE_IPS`, and `PROJECT` variables at the top of the script to match your setup.

```bash
# RAID 0 SSD deployment
chmod +x replicasDeployment.sh
./replicasDeployment.sh

# RAM disk deployment (core family comparison)
chmod +x coreFamilyScalability.sh
./coreFamilyScalability.sh
```

## Usage

### Running TigerBeetle Manually (3-Replica Cluster)

```bash
# Format data files
./tigerbeetle format --cluster=0 --replica-count=3 --replica=0 ./0_0.tigerbeetle
./tigerbeetle format --cluster=0 --replica-count=3 --replica=1 ./0_1.tigerbeetle
./tigerbeetle format --cluster=0 --replica-count=3 --replica=2 ./0_2.tigerbeetle

# Start the cluster
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_0.tigerbeetle &
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_1.tigerbeetle &
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_2.tigerbeetle &

# Connect a client
./tigerbeetle repl --cluster=0 --addresses=3000
```

```
> create_accounts id=1 code=10 ledger=700, id=2 code=10 ledger=700;
> create_transfers id=1 debit_account_id=1 credit_account_id=2 amount=10 ledger=700 code=10;
> lookup_accounts id=1, id=2;
```

### Factorial Design Input Format

`ExperimentsAnalysis.py` expects a plain text file with 8 lines (one per experiment), each containing 3 space-separated throughput values (one per replication):

```
152806 150807 151811
172138 169769 173420
...
```

## What I Learned / Challenges

The hardest part was correctly applying the 2^(7-4) fractional factorial design, specifically getting the confounding structure right. With only 8 runs to estimate 7 effects, factors D, E, F, and G are fully aliased with two-way and three-way interactions of A, B, and C. Getting the sign assignments in the design matrix correct, and then verifying that SST = SS_model + SSE to six decimal places, required careful cross-referencing with theory.

On the infrastructure side, setting up RAID 0 across GCP VMs non-interactively (no terminal, pure `gcloud compute ssh --command`) required working around `mdadm`'s interactive prompts and handling idempotency, the scripts needed to detect whether RAID was already mounted before attempting to create it again, since a failed mid-run would leave the disks in a partially initialized state.
