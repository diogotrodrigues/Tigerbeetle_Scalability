import matplotlib.pyplot as plt
import numpy as np

filename = "cores.txt"

with open(filename, 'r') as file:
    lines = file.readlines()


configs = ["N1 (2.2GHz)", "N2 (2.6GHz)", "N4 (2.9GHz)"]
throughput = []
measurements = {}

for i, line in enumerate(lines):
    line = line.strip()
    
    if len(line) == 0:
        continue
    
    values = [float(x) for x in line.split()]
    
    if len(values) > 0:
        config_name = configs[i]
        avg_throughput = np.mean(values)
        throughput.append(avg_throughput)
        measurements[config_name] = values

configs_display = configs[:len(throughput)]
throughput_values = np.array(throughput)

print("=== Core Throughput Analysis ===")
print("Configuration averages:")
for i, config in enumerate(configs_display):
    avg = throughput_values[i]
    values = measurements[config]
    print(f"{config}: {avg:.0f} tx/s (measurements: {', '.join(f'{v:.0f}' for v in values)})")


plt.figure(figsize=(10, 6))


bars = plt.bar(configs_display, throughput_values, 
               width=0.3,  
               color='steelblue', 
               edgecolor='darkblue',
               alpha=0.7)


plt.title('Core Family Throughput', fontsize=14, fontweight='bold')
plt.xlabel('Core Family', fontsize=12)
plt.ylabel('Throughput (tx/s)', fontsize=12)
plt.ylim(0, max(throughput_values) * 1.1)


plt.grid(axis='y', alpha=0.3)

max_throughput = max(throughput_values)
min_throughput = min(throughput_values)
range_throughput = max_throughput - min_throughput

legend_text = [
    f'Max: {max_throughput:.0f} tx/s',
    f'Min: {min_throughput:.0f} tx/s', 
    f'Range: {range_throughput:.0f} tx/s'
]

plt.savefig('core_throughput_analysis.png', dpi=100, bbox_inches='tight')
print(f"\nPlot saved as: core_throughput_analysis.png")

plt.close()

print("Analysis complete!")