#!/bin/bash

# TigerBeetle 3-VM Deployment with Benchmark and RAID 0
set -e

# Configuration
TB_BINARY="tigerbeetle"
CLUSTER_ID="0"
REPLICA_COUNT=3
TB_PORT=3001

# VMs configuration
INSTANCE_NAMES=("tigerbeetle-0-n2" "tigerbeetle-1-n2" "tigerbeetle-2-n2")
INSTANCE_IPS=("10.128.0.22" "10.128.0.23" "10.128.0.25")
ZONE="us-central1-a"
PROJECT="tigerbeetle"

# RAID 0 configuration
RAID_DEVICE="/dev/md0"
RAID_MOUNT_PATH="/mnt/raid0"
DISK_DEVICES=("/dev/nvme0n1" "/dev/nvme0n2")  # Two local SSDs for RAID 0

# Benchmark configuration
BENCHMARK_CLIENTS=4
ACCOUNT_COUNT=100000
TRANSFER_COUNT=25000000
DISTRIBUTION="zipfian" 
HOT_ACCOUNT_NUMBER=1000
HOT_TRANSFER_PERCENTAGE=80
SEED=42
GRID_CACHE_SIZE='10GiB'
OUTPUT_FILE="experiment7_v3_results.txt"

# Build TigerBeetle
build_tigerbeetle() {
    echo "Building TigerBeetle..."
    zig build -Drelease -Dtarget=x86_64-linux
    if [ -f "$TB_BINARY" ]; then
        echo "Build successful"
    else
        echo "Build failed"
        exit 1
    fi
}

# Deploy to VMs
deploy_to_vms() {
    echo "Deploying to VMs..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        echo "Deploying to $instance..."
        gcloud compute scp $TB_BINARY $instance:/home/YOURUSER/ --zone=$ZONE --project=$PROJECT
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            sudo mv /home/YOURUSER/$TB_BINARY /usr/local/bin/
            sudo chmod +x /usr/local/bin/$TB_BINARY
        "
    done
}

# Setup RAID 0 on VMs
setup_raid0() {
    echo "Setting up RAID 0 storage on VMs..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        echo "Setting up RAID 0 on $instance..."
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            # Install mdadm if not present
            if ! command -v mdadm >/dev/null 2>&1; then
                echo 'Installing mdadm...'
                sudo apt-get update
                sudo apt-get install -y mdadm
            fi

            # Create mount point
            sudo mkdir -p $RAID_MOUNT_PATH
            
            # Check if RAID is already mounted
            if mountpoint -q $RAID_MOUNT_PATH; then
                echo 'RAID 0 already mounted at $RAID_MOUNT_PATH'
            else
                echo 'Setting up RAID 0...'
                
                # Check if both SSD devices exist
                for device in ${DISK_DEVICES[@]}; do
                    if [ ! -e \$device ]; then
                        echo 'ERROR: SSD device \$device not found.'
                        echo 'Available block devices:'
                        lsblk
                        echo 'Please ensure both local SSDs are attached to the VMs.'
                        exit 1
                    fi
                    echo \"Found SSD device: \$device\"
                done
                
                # Stop any existing RAID device
                if [ -e $RAID_DEVICE ]; then
                    echo 'RAID device $RAID_DEVICE already exists, stopping it...'
                    sudo mdadm --stop $RAID_DEVICE 2>/dev/null || true
                    sleep 2
                fi

                # Clear any existing RAID signatures
                for device in ${DISK_DEVICES[@]}; do
                    sudo mdadm --zero-superblock \$device 2>/dev/null || true
                done
                
                # Create RAID 0 array
                echo \"Creating RAID 0 array with devices: ${DISK_DEVICES[@]}\"
                sudo mdadm --create --verbose $RAID_DEVICE --level=0 --raid-devices=2 ${DISK_DEVICES[@]}
                
                # Wait for RAID to be assembled
                sleep 3
                
                # Create filesystem on RAID
                echo \"Formatting $RAID_DEVICE with ext4...\"
                sudo mkfs.ext4 -F $RAID_DEVICE
                
                # Mount the RAID device
                echo \"Mounting $RAID_DEVICE to $RAID_MOUNT_PATH...\"
                sudo mount $RAID_DEVICE $RAID_MOUNT_PATH
                
                # Update fstab for automatic mounting on reboot
                echo \"Updating /etc/fstab for persistence...\"
                # Get RAID UUID
                RAID_UUID=\$(sudo blkid -s UUID -o value $RAID_DEVICE)
                # Remove existing entry if any
                sudo sed -i \"\\|$RAID_MOUNT_PATH|d\" /etc/fstab
                echo \"UUID=\$RAID_UUID $RAID_MOUNT_PATH ext4 discard,defaults,nofail 0 2\" | sudo tee -a /etc/fstab
                
                # Save RAID configuration
                sudo mkdir -p /etc/mdadm
                sudo mdadm --detail --scan | sudo tee -a /etc/mdadm/mdadm.conf
                sudo update-initramfs -u
                
                # Set appropriate permissions
                sudo chmod a+w $RAID_MOUNT_PATH
                
                echo 'RAID 0 setup completed successfully'
            fi
            
            # Create TigerBeetle directory
            mkdir -p $RAID_MOUNT_PATH/tigerbeetle
            echo 'TigerBeetle directory created on RAID 0'
        "
    done
}

# Check RAID 0 status
check_raid_status() {
    echo "=== RAID 0 Status ==="
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo \"$instance:\"
            if mountpoint -q $RAID_MOUNT_PATH; then
                echo \"  ✓ RAID 0: MOUNTED at $RAID_MOUNT_PATH\"
                echo \"  Storage info:\"
                df -h $RAID_MOUNT_PATH | tail -1
                echo \"  RAID details:\"
                sudo mdadm --detail $RAID_DEVICE 2>/dev/null | grep -E '(State|Active|Working|Failed|Spare)' || echo \"    Could not get RAID details\"
            else
                echo \"  ✗ RAID 0: NOT MOUNTED\"
            fi
        "
    done
}

# Stop any existing TigerBeetle processes
stop_existing_processes() {
    echo "Stopping any existing TigerBeetle processes..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo 'Stopping any existing processes on $instance...'
            if [ -f $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid ]; then
                PID=\$(cat $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid)
                kill \$PID 2>/dev/null || true
                sleep 1
                kill -9 \$PID 2>/dev/null || true
                rm -f $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid
            fi
            pkill -f 'tigerbeetle start' 2>/dev/null || true
            sleep 2
            # Kill any processes still using port 3001
            sudo lsof -ti:3001 | xargs -r sudo kill -9 2>/dev/null || true
            echo 'Cleanup completed on $instance'
        " &
    done
    wait
    echo "All existing processes stopped"
}

# Format replicas on RAID 0
format_replicas() {
    echo "Formatting replicas on RAID 0..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo 'Formatting replica $i on RAID 0...'
            rm -f $RAID_MOUNT_PATH/tigerbeetle/*.tigerbeetle
            tigerbeetle format --cluster=$CLUSTER_ID --replica-count=$REPLICA_COUNT --replica=$i $RAID_MOUNT_PATH/tigerbeetle/replica_$i.tigerbeetle
            echo 'Replica $i formatted successfully on RAID 0'
        " &
    done
    wait
    echo "All replicas formatted on RAID 0"
}

# Start replicas from RAID 0 (same approach as your working script)
start_replicas() {
    echo "Starting replicas from RAID 0..."
    local addresses=""
    for ip in "${INSTANCE_IPS[@]}"; do
        addresses="${addresses},$ip:$TB_PORT"
    done
    addresses="${addresses:1}"
    
    echo "Cluster addresses: $addresses"
    
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo 'Starting replica $i from RAID 0...'
            nohup tigerbeetle start --addresses=$addresses --cache-grid=$GRID_CACHE_SIZE $RAID_MOUNT_PATH/tigerbeetle/replica_$i.tigerbeetle > $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.log 2>&1 &
            echo \$! > $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid
            echo 'Replica $i started with PID: \$(cat $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid)'
        " &
    done
    wait
    
    # Wait longer for cluster to be ready and stabilize
    echo "Waiting for cluster to be ready..."
    sleep 20
    echo "All replicas started from RAID 0"
}

# Run benchmark on the first replica VM with result filtering
run_benchmark() {
    echo "Running benchmark on tigerbeetle-0-n2..."
    
    # Build addresses string for benchmark
    local benchmark_addresses=""
    for ip in "${INSTANCE_IPS[@]}"; do
        benchmark_addresses="${benchmark_addresses},$ip:$TB_PORT"
    done
    benchmark_addresses="${benchmark_addresses:1}"
    
    # Clear output file
    echo "TigerBeetle Cluster Benchmark Results (RAID 0)" > "$OUTPUT_FILE"
    echo "=============================================" >> "$OUTPUT_FILE"
    echo "Cluster: $benchmark_addresses" >> "$OUTPUT_FILE"
    echo "Storage: RAID 0 at $RAID_MOUNT_PATH" >> "$OUTPUT_FILE"
    echo "Devices: ${DISK_DEVICES[@]}" >> "$OUTPUT_FILE"
    echo "VM Configuration: $(echo "${INSTANCE_NAMES[@]}")" >> "$OUTPUT_FILE"
    echo "Timestamp: $(date)" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
    
    # Wait a bit longer for cluster to stabilize
    echo "Waiting for cluster to stabilize before benchmark..."
    sleep 10
    
    # Run benchmark with result filtering
    local test_name="3-Node Cluster Benchmark (RAID 0)"
    local flags="--addresses='$benchmark_addresses' --clients=$BENCHMARK_CLIENTS --account-count=$ACCOUNT_COUNT --transfer-count=$TRANSFER_COUNT --account-distribution=$DISTRIBUTION --account-count-hot=$HOT_ACCOUNT_NUMBER --transfer-hot-percent=$HOT_TRANSFER_PERCENTAGE --transfer-batch-delay-us=200 --seed=$SEED"
    
    echo "==== $test_name ===="
    echo "Flags: $flags"

    # Run benchmark and capture output
    echo "Starting benchmark on tigerbeetle-0-n2..."
    local result
    result=$(gcloud compute ssh tigerbeetle-0-n2 --zone=$ZONE --project=$PROJECT --command="
        cd $RAID_MOUNT_PATH/tigerbeetle
        tigerbeetle benchmark \
            --addresses='$benchmark_addresses' \
            --clients=$BENCHMARK_CLIENTS \
            --account-count=$ACCOUNT_COUNT \
            --transfer-count=$TRANSFER_COUNT \
            --account-distribution=$DISTRIBUTION \
            --account-count-hot=$HOT_ACCOUNT_NUMBER \
            --transfer-hot-percent=$HOT_TRANSFER_PERCENTAGE \
            --seed=$SEED 
    " 2>&1)
    
    # Display the full result
    echo "$result"
    
    # Filter and save the important parts to the output file
    {
        echo "==== $test_name ===="
        echo "Flags: $flags"
        echo "$result" | awk '/batches in/ {p=1} p; /query latency p100/ {print; exit}' | grep -v warning
        echo ""
    } >> "$OUTPUT_FILE"
    
    echo "Benchmark completed. Results saved to $OUTPUT_FILE"
}

# Stop replicas
stop_replicas() {
    echo "Stopping replicas..."
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo 'Stopping replica $i...'
            if [ -f $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid ]; then
                PID=\$(cat $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid)
                kill \$PID 2>/dev/null || true
                sleep 1
                kill -9 \$PID 2>/dev/null || true
                rm -f $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid
            fi
            pkill -f 'tigerbeetle start' 2>/dev/null || true
            echo 'Replica $i stopped'
        " &
    done
    wait
    echo "All replicas stopped"
}

# Show status
show_status() {
    echo "=== Cluster Status ==="
    for i in "${!INSTANCE_NAMES[@]}"; do
        local instance="${INSTANCE_NAMES[$i]}"
        local ip="${INSTANCE_IPS[$i]}"
        gcloud compute ssh $instance --zone=$ZONE --project=$PROJECT --command="
            echo -n \"  $instance: \"
            if pgrep -f 'tigerbeetle start' > /dev/null; then
                echo \"RUNNING ($ip:$TB_PORT)\"
                echo \"    Storage: RAID 0 at $RAID_MOUNT_PATH\"
                if [ -f $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid ]; then
                    echo \"    PID: \$(cat $RAID_MOUNT_PATH/tigerbeetle/tigerbeetle_$i.pid)\"
                fi
            else
                echo \"STOPPED\"
            fi
        "
    done
    echo "Connection: --addresses=${INSTANCE_IPS[0]}:$TB_PORT,${INSTANCE_IPS[1]}:$TB_PORT,${INSTANCE_IPS[2]}:$TB_PORT"
}

# Main execution
main() {
    echo "TigerBeetle 3-Node Cluster Benchmark with RAID 0"
    echo "================================================"
    
    # Build and deploy
    build_tigerbeetle
    deploy_to_vms
    setup_raid0
    check_raid_status
    
    # Stop any existing processes before starting new ones
    stop_existing_processes
    
    format_replicas
    start_replicas
    show_status
    
    # Run benchmark
    echo ""
    echo "Starting benchmark..."
    run_benchmark
    
    # Keep running until user stops
    echo ""
    echo "Benchmark completed successfully!"
    echo "Cluster is still running. Press Ctrl+C to stop the cluster."
    echo "RAID 0 storage is active at $RAID_MOUNT_PATH on each node"
    
    # Wait for Ctrl+C
    while true; do
        sleep 1
    done
}

# Handle Ctrl+C
trap 'echo ""; echo "Stopping cluster..."; stop_replicas; check_raid_status; echo "Done!"; exit 0' SIGINT SIGTERM

# Run
main