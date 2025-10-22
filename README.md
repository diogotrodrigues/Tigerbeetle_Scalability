# TigerBeetle Scalability Analysis Project

This repository contains a comprehensive analysis of TigerBeetle's scalability characteristics using the Universal Scalability Law (USL) and a Fractional Factorial Design experiment. The project includes benchmark scripts, performance measurements and analysis tools.

## Repository Structure

### **Key Files**

#### Benchmark Scripts and Analysis
- **`num_replicas_benchmark.sh`** - Replica scaling benchmark script (1-6 replicas)
- **`tigerbeetle_usl_analysis.R`** - Universal Scalability Law analysis for replica scaling data
- **`replicasDeployment.sh`** - Fractional Fatorial Design script in Google Cloud (3 replicas)
- **`coreFamilyScalability.sh`** - Core Family analysis script in Google Cloud (3 replicas)
- **`coreAnalysis.py`** - Core Family analysis
- **`ExperimentsAnalysis.py`** - Fractional Fatorial Design analysis

## Quick Demo: Running TigerBeetle with Multiple Clients and Servers

This demo shows how to run a simple TigerBeetle cluster with multiple replicas and connect clients to perform basic financial operations.

### Prerequisites

```bash
# Build TigerBeetle
zig build
# Ensure TigerBeetle binary exists and is executable
ls -la ./tigerbeetle
```

### Demo: 3-Server TigerBeetle Cluster with Client Operations

#### Step 1: Start the TigerBeetle Cluster (3 Replicas)
```bash
# Clean up any existing database files
rm -f ./*.tigerbeetle

# Format the data files
./tigerbeetle format --cluster=0 --replica-count=3 --replica=0 ./0_0.tigerbeetle
./tigerbeetle format --cluster=0 --replica-count=3 --replica=1 ./0_1.tigerbeetle
./tigerbeetle format --cluster=0 --replica-count=3 --replica=2 ./0_2.tigerbeetle

# Start the 3 replicas
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_0.tigerbeetle &
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_1.tigerbeetle &
./tigerbeetle start --addresses=127.0.0.1:3000,127.0.0.1:3001,127.0.0.1:3002 ./0_2.tigerbeetle &

# On separate terminals connect max 64 clients always using this command
./tigerbeetle repl --cluster=0 --addresses=3000

# Create account
create_accounts id=1 code=10 ledger=700, id=2 code=10 ledger=700;
lookup_accounts id=1, id=2;

# The output should look like this
{
  "id": "1",
  "user_data": "0",
  "ledger": "700",
  "code": "10",
  "flags": [],
  "debits_pending": "0",
  "debits_posted": "0",
  "credits_pending": "0",
  "credits_posted": "0"
}
{
  "id": "2",
  "user_data": "0",
  "ledger": "700",
  "code": "10",
  "flags": "",
  "debits_pending": "0",
  "debits_posted": "0",
  "credits_pending": "0",
  "credits_posted": "0"
}

# Create a transaction
create_transfers id=1 debit_account_id=1 credit_account_id=2 amount=10 ledger=700 code=10;
lookup_accounts id=1, id=2;

# The output should look like this
{
  "id": "1",
  "user_data": "0",
  "ledger": "700",
  "code": "10",
  "flags": [],
  "debits_pending": "0",
  "debits_posted": "10",
  "credits_pending": "0",
  "credits_posted": "0"
}
{
  "id": "2",
  "user_data": "0",
  "ledger": "700",
  "code": "10",
  "flags": "",
  "debits_pending": "0",
  "debits_posted": "0",
  "credits_pending": "0",
  "credits_posted": "10"
}

# There is no graceful way to stop the replicas, just execute:
^C
```

## Repository Usage

### Running Benchmarks
```bash
# If it's the first time running the benchmark execute these 2 commands
zig build -Drelease
chmod +x num_replicas_benchmark.sh
# To run our benchmark execute the following command
./num_replicas_benchmark.sh

# To run the experiments of the fractional factorial design in google cloud execute the following script
./replicasDeployment.sh

# To run the experiments for core family analysis in google cloud execute the following script
./coreFamilyScalability.sh
```

### Analyzing Results
```bash
# View existing results
cat replica_scaling_results_summary.txt
# USL analysis
Rscript tigerbeetle_usl_analysis.R
# Core Family analysis
python3 coreAnalysis.py
```