import numpy as np
import re
from scipy.optimize import curve_fit
import matplotlib.pyplot as plt

# Initialize empty lists to store the extracted values
throughput = []
latency_p50 = []
latency_p99 = []

# Function to extract numeric value after a specific tag
def extract_value(line, tag):
    # More flexible regex to match integers or floats, with optional spaces
    match = re.search(rf"{tag}\s*=\s*(\d+\.?\d*)\s*(tx/s|ms)", line)
    if match:
        return float(match.group(1))
    else:
        print(f"No match for tag '{tag}' in line: {line}")
        return None

# Read the text file
file_path = "replica_scaling_results_summary.txt"  # Replace with your actual file path
with open(file_path, "r") as file:
    for line in file:
        line = line.strip()
        # Extract values for each tag
        if "load accepted =" in line:
            value = extract_value(line, "load accepted")
            if value is not None:
                throughput.append(value)
        elif "batch latency p50  =" in line:
            value = extract_value(line, "batch latency p50")
            if value is not None:
                latency_p50.append(value)
        elif "batch latency p99  =" in line:
            value = extract_value(line, "batch latency p99")
            if value is not None:
                latency_p99.append(value)

# Convert lists to NumPy arrays
throughput = np.array(throughput)
latency_p50 = np.array(latency_p50)
latency_p99 = np.array(latency_p99)

# Print the arrays to verify
print("throughput =", throughput, "# tx/s")
print("latency_p50 =", latency_p50, "# ms")
print("latency_p99 =", latency_p99, "# ms")

# Performance data from TigerBeetle replica scaling tests
replicas = np.array([1, 2, 3, 4, 5, 6])  # Number of replicas

def usl_model(n, lam, sigma, kappa):
    """Universal Scalability Law model"""
    return (lam * n) / (1 + sigma * (n - 1) + kappa * n * (n - 1))

def fit_usl(replicas, throughput):
    """Fit USL parameters to the data"""
    # Initial parameter estimates
    initial_guess = [throughput[0], 0.1, 0.01]

    try:
        # Fit the curve
        params, covariance = curve_fit(usl_model, replicas, throughput, p0=initial_guess)
        return params, covariance
    except Exception as e:
        print(f"Error fitting USL model: {e}")
        return None, None

def calculate_metrics(params):
    """Calculate key USL metrics"""
    lam, sigma, kappa = params

    # Optimal number of replicas (maximum throughput)
    if kappa > 0:
        n_opt = np.sqrt((1 - sigma) / kappa)
    else:
        n_opt = float('inf')

    # Maximum throughput
    if n_opt != float('inf'):
        x_max = usl_model(n_opt, lam, sigma, kappa)
    else:
        x_max = lam / (1 + sigma)

    return n_opt, x_max

def plot_results(replicas, throughput, params):
    """Plot actual vs predicted throughput"""
    lam, sigma, kappa = params

    # Generate smooth curve for plotting
    n_range = np.linspace(1, 6, 100)
    predicted_throughput = usl_model(n_range, lam, sigma, kappa)

    plt.figure(figsize=(12, 8))

    # Plot actual data
    plt.subplot(2, 1, 1)
    plt.scatter(replicas, throughput, color='red', s=100, label='Actual Data', zorder=5)
    plt.plot(n_range, predicted_throughput, 'b-', label='USL Model', linewidth=2)
    plt.xlabel('Number of Replicas')
    plt.ylabel('Throughput (tx/s)')
    plt.title('TigerBeetle Throughput vs Number of Replicas (Replica Scaling)')
    plt.legend()
    plt.grid(True, alpha=0.3)

    # Plot latency
    plt.subplot(2, 1, 2)
    plt.scatter(replicas, latency_p50, color='orange', s=100, label='P50 Latency')
    plt.scatter(replicas, latency_p99, color='red', s=100, label='P99 Latency')

    # Fit polynomial trend lines for latencies
    p50_poly = np.polyfit(np.log(replicas), np.log(latency_p50), 1)
    p99_poly = np.polyfit(np.log(replicas), np.log(latency_p99), 1)

    # Generate smooth curves for trend lines
    replica_range = np.linspace(1, 6, 100)
    p50_trend = np.exp(np.polyval(p50_poly, np.log(replica_range)))
    p99_trend = np.exp(np.polyval(p99_poly, np.log(replica_range)))

    plt.plot(replica_range, p50_trend, '--', color='orange', alpha=0.8, label='P50 Trend')
    plt.plot(replica_range, p99_trend, '--', color='red', alpha=0.8, label='P99 Trend')

    plt.xlabel('Number of Replicas')
    plt.ylabel('Latency (ms)')
    plt.title('TigerBeetle Latency vs Number of Replicas (Replica Scaling)')
    plt.legend()
    plt.grid(True, alpha=0.3)

    plt.tight_layout()
    plt.savefig('tigerbeetle_replica_scaling_usl_analysis.png', dpi=300, bbox_inches='tight')
    print(f"Plot saved as 'tigerbeetle_replica_scaling_usl_analysis.png'")
    # plt.show()  # Commented out to avoid timeout issues

def main():
    print("Universal Scalability Law Analysis for TigerBeetle Replica Scaling")
    print("=" * 70)

    # Display raw data
    print("\nRaw Performance Data:")
    print(f"{'Replicas':<10} {'Throughput (tx/s)':<18} {'P50 Latency (ms)':<16}")
    print("-" * 44)
    for i in range(len(replicas)):
        print(f"{replicas[i]:<10} {throughput[i]:<18} {latency_p50[i]:<16}")

    # Fit USL model
    print("\nFitting Universal Scalability Law model...")
    params, covariance = fit_usl(replicas, throughput)

    if params is not None:
        lam, sigma, kappa = params

        print(f"\nUSL Parameters:")
        print(f"λ (lambda) = {lam:.2f} tx/s (throughput coefficient)")
        print(f"σ (sigma)  = {sigma:.6f} (contention coefficient)")
        print(f"κ (kappa)  = {kappa:.8f} (coherency coefficient)")

        # Calculate R-squared
        predicted = usl_model(replicas, lam, sigma, kappa)
        ss_res = np.sum((throughput - predicted) ** 2)
        ss_tot = np.sum((throughput - np.mean(throughput)) ** 2)
        r_squared = 1 - (ss_res / ss_tot)
        print(f"\nModel Fit Quality:")
        print(f"R-squared = {r_squared:.4f}")

        # Calculate key metrics
        n_opt, x_max = calculate_metrics(params)
        print(f"\nScalability Metrics:")
        if n_opt != float('inf') and n_opt > 0:
            print(f"Optimal replica count: {n_opt:.1f}")
            print(f"Maximum throughput: {x_max:.0f} tx/s")
        else:
            print("System shows linear scaling (no optimal point)")

        # Show predicted vs actual
        print(f"\nPredicted vs Actual Throughput:")
        print(f"{'Replicas':<10} {'Actual':<10} {'Predicted':<12} {'Error %':<8}")
        print("-" * 40)
        for i, n in enumerate(replicas):
            pred = usl_model(n, lam, sigma, kappa)
            error = abs(throughput[i] - pred) / throughput[i] * 100
            print(f"{n:<10} {throughput[i]:<10.0f} {pred:<12.0f} {error:<8.1f}")

        # Performance analysis
        print(f"\nPerformance Analysis:")
        if sigma > 0.1:
            print(f"- High contention detected (σ = {sigma:.4f})")
            print("  Consider reducing lock contention or serialization points")

        if kappa > 0.001:
            print(f"- Significant coordination overhead (κ = {kappa:.6f})")
            print("  Consider reducing inter-replica communication")

        if n_opt < 10 and n_opt > 0:
            print(f"- System peaks at ~{n_opt:.0f} replicas, then degrades")
            print("  Adding more replicas beyond this point will hurt performance")

        # Create visualization
        plot_results(replicas, throughput, params)

    else:
        print("Failed to fit USL model to the data")

if __name__ == "__main__":
    main()