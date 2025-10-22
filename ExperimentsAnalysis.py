"""
TigerBeetle Fractional Factorial Experiment Analysis (2^(7-4) design)
Simplified functional approach for matrix analysis, SSy calculation, and effect estimation
"""

import pandas as pd
import numpy as np
import re
import sys
from datetime import datetime

FACTORS = {
    'A': {'name': 'IOPS', 'levels': {-1: '180,000', 1: '360,000'}},
    'B': {'name': 'Grid Cache Size', 'levels': {-1: '1G', 1: '24G'}},
    'C': {'name': 'Compaction Frequency', 'levels': {-1: 32, 1: 128}},
    'D': {'name': 'IO Max Write (AB)', 'levels': {-1: -1, 1: 1}},
    'E': {'name': 'WAL Size (AC)', 'levels': {-1: 1, 1: -1}},
    'F': {'name': 'Prepare Pipeline Size (BC)', 'levels': {-1: 1, 1: -1}},
    'G': {'name': '? (ABC)', 'levels': {-1: -1, 1: 1}}
}

def create_design_matrix():
    """Creates the design matrix based on the screenshot"""
    design = pd.DataFrame([
        #  A   B   C   D   E   F   G    (IOPS, Cache, Compact, IO, WAL, Pipeline, ?)
        [-1, -1, -1,  1,  1,  1, -1],  # Exp 1: 180k IOPS, 1G, 32, 1, 1, 1, -1
        [ 1, -1, -1, -1, -1,  1,  1],  # Exp 2: 360k IOPS, 1G, 32, -1, -1, -1, 1
        [-1,  1, -1, -1,  1, -1,  1],  # Exp 3: 180k IOPS, 24G, 32, -1, -1, 1, -1
        [ 1,  1, -1,  1, -1, -1, -1],  # Exp 4: 360k IOPS, 24G, 32, 1, 1, -1, -1
        [-1, -1,  1,  1, -1, -1,  1],  # Exp 5: 180k IOPS, 1G, 128, 1, -1, -1, 1
        [ 1, -1,  1, -1,  1, -1, -1],  # Exp 6: 360k IOPS, 1G, 128, -1, -1, 1, -1
        [-1,  1,  1, -1, -1,  1, -1],  # Exp 7: 180k IOPS, 24G, 128, -1, 1, -1, -1
        [ 1,  1,  1,  1,  1,  1,  1],  # Exp 8: 360k IOPS, 24G, 128, 1, 1, 1, 1
    ], columns=['A', 'B', 'C', 'D', 'E', 'F', 'G'])

    design.insert(0, 'Experiment', range(1, 9))
    return design

def load_experiment_data(results_file='experimentsSSD.txt'):
    """
    Load experiment results from a single txt file with individual replications
    Expected format: 8 lines, each with 3 throughput values separated by spaces
    Returns both averaged data and individual replication data for error calculation
    """
    print(f"Loading experiment data from: {results_file}")

    design_matrix = create_design_matrix()
    results_data = []
    replication_data = []  # Store individual replications

    try:
        with open(results_file, "r") as file:
            lines = file.readlines()

        if len(lines) < 8:
            print(f"Error: Expected 8 lines of data, found {len(lines)}")
            sys.exit(1)

        for exp_num in range(1, 9):
            line = lines[exp_num - 1].strip()

            # Split the line to get the 3 throughput values
            values = line.split()

            if len(values) != 3:
                print(f"Error: Line {exp_num} should have 3 values, found {len(values)}: {line}")
                sys.exit(1)

            try:
                # Convert to float and calculate average
                throughput_values = [float(val) for val in values]
                avg_throughput = np.mean(throughput_values)

                # Get design matrix row for this experiment
                design_row = design_matrix[design_matrix['Experiment'] == exp_num].iloc[0]

                # Store averaged data for main analysis
                result_record = {
                    'Experiment': exp_num,
                    'y': avg_throughput,  # Response variable (average of 3 values)
                    'A': design_row['A'], 'B': design_row['B'], 'C': design_row['C'],
                    'D': design_row['D'], 'E': design_row['E'], 'F': design_row['F'], 'G': design_row['G']
                }
                results_data.append(result_record)

                # Store individual replications for error calculation
                for j, y_value in enumerate(throughput_values, 1):
                    rep_record = {
                        'Experiment': exp_num,
                        'Replication': j,
                        'y_ij': y_value,
                        'A': design_row['A'], 'B': design_row['B'], 'C': design_row['C'],
                        'D': design_row['D'], 'E': design_row['E'], 'F': design_row['F'], 'G': design_row['G']
                    }
                    replication_data.append(rep_record)

                print(f"Experiment {exp_num}: {throughput_values} → avg: {avg_throughput:.2f} tx/s")

            except ValueError as e:
                print(f"Error converting values to numbers in line {exp_num}: {line}")
                print(f"Error: {e}")
                sys.exit(1)

    except FileNotFoundError:
        print(f"Error: File '{results_file}' not found!")
        sys.exit(1)
    except Exception as e:
        print(f"Error reading {results_file}: {e}")
        sys.exit(1)

    return pd.DataFrame(results_data), pd.DataFrame(replication_data)

def calculate_effects_and_ssy(data, replication_data):
    """
    2^(7-4) Factorial Design Analysis 

    Goal:
    - Quantify the impact of each factor
    - Quantify the impact of their interactions
    - Factor importance is given by the proportion of the variation

    - SST = SSA + SSB + SSC + ... + SSE
    - SST = 2^k × r × q_factor² + ... + SSE
    - Effect proportions = SS_factor / SS_T
    """

    # Step 1: Calculate overall mean from all individual observations
    all_y_values = replication_data['y_ij'].values
    y_grand_mean = np.mean(all_y_values)

    print(f"\n{'='*80}")
    print("2^(7-4) FACTORIAL DESIGN ANALYSIS")
    print(f"{'='*80}")

    # Step 2: Calculate factor coefficients (q_factors) from averaged data
    n = len(data)  # Number of treatment combinations (8)
    r = 3  # Number of replications
    y_values = data['y'].values  # Averaged responses

    print(f"Design parameters:")
    print(f"k = 7 factors, p = 4 (2^(7-4) design)")
    print(f"n = 2^(k-p) = {n} treatment combinations")
    print(f"r = {r} replications per treatment")
    print(f"Total observations = {n} × {r} = {len(all_y_values)}")
    print(f"Grand mean (ȳ): {y_grand_mean:.2f} tx/s")

    print(f"\n{'='*80}")
    print("DESIGN MATRIX AND AVERAGED RESPONSES")
    print(f"{'='*80}")
    print(f"{'Exp':<5} {'A':<5} {'B':<5} {'C':<5} {'D':<5} {'E':<5} {'F':<5} {'G':<5} {'y_avg (tx/s)':<12}")
    print("-" * 80)
    for _, row in data.iterrows():
        print(f"{int(row['Experiment']):<5} {int(row['A']):>4} {int(row['B']):>4} {int(row['C']):>4} "
              f"{int(row['D']):>4} {int(row['E']):>4} {int(row['F']):>4} {int(row['G']):>4} {row['y']:>11.2f}")

    # Step 3: Calculate effect coefficients (q_factors)
    # For 2^k design: q_factor = Effect/2 = Contrast/(2 × n/2) = Contrast/n
    effects = {}
    contrasts = {}
    q_factors = {}  # Model coefficients

    print(f"\n{'='*80}")
    print("FACTOR EFFECT ESTIMATION")
    print(f"{'='*80}")
    print(f"{'Factor':<8} {'Contrast':<12} {'Effect':<12} {'q_factor':<12}")
    print("-" * 50)

    for factor in ['A', 'B', 'C', 'D', 'E', 'F', 'G']:
        # Calculate contrast from averaged data
        signs = data[factor].values
        contrast = np.sum(signs * y_values)
        contrasts[factor] = contrast

        # Effect = Contrast / (n/2) for 2^k designs
        effect = contrast / (n / 2)
        effects[factor] = effect

        # Model coefficient: q = Effect/2
        q_factor = effect / 2
        q_factors[factor] = q_factor

        print(f"{factor:<8} {contrast:>10.2f} {effect:>10.2f} {q_factor:>10.2f}")

    # Step 4: Calculate Sum of Squares for each factor
    print(f"\n{'='*80}")
    print("SUM OF SQUARES DECOMPOSITION")
    print(f"{'='*80}")

    ss_factors = {}
    ss_model = 0

    print(f"{'Factor':<8} {'q_factor²':<12} {'2^k×r':<8} {'SS_factor':<15} {'% of SST':<10}")
    print("-" * 65)

    factor_multiplier = n * r  # 2^k × r = 8 × 3 = 24

    for factor in ['A', 'B', 'C', 'D', 'E', 'F', 'G']:
        q_squared = q_factors[factor] ** 2
        ss_factor = factor_multiplier * q_squared
        ss_factors[factor] = ss_factor
        ss_model += ss_factor

        print(f"{factor:<8} {q_squared:>10.2f} {factor_multiplier:<8} {ss_factor:>13.2f} {'TBD':<10}")

    # Step 5: Calculate Total Sum of Squares (SST) from all individual observations
    # SST = Σ(y_ij - ȳ)² for all individual observations
    ss_total = np.sum((all_y_values - y_grand_mean) ** 2)

    print(f"\n{'='*80}")
    print("TOTAL VARIATION CALCULATION")
    print(f"{'='*80}")
    print(f"SST = Σ(y_ij - ȳ)² = {ss_total:.2f}")
    print(f"where ȳ = {y_grand_mean:.2f} tx/s (grand mean of all {len(all_y_values)} observations)")

    # Step 6: Calculate Error Sum of Squares (SSE)
    print(f"\n{'='*80}")
    print("ERROR ESTIMATION")
    print(f"{'='*80}")

    q0 = y_grand_mean  # Intercept

    print(f"Model coefficients:")
    print(f"q₀ (intercept): {q0:.2f}")
    for factor, q in q_factors.items():
        print(f"q_{factor}: {q:.2f}")

    # Calculate predicted values and errors for each individual observation
    sse = 0
    errors = []

    print(f"\n{'Exp':<5} {'Rep':<5} {'y_ij':<10} {'ŷ_i':<10} {'e_ij':<10} {'e_ij²':<10}")
    print("-" * 60)

    for _, rep_row in replication_data.iterrows():
        exp_num = int(rep_row['Experiment'])
        rep_num = int(rep_row['Replication'])
        y_ij = rep_row['y_ij']  # Observed value

        # Calculate predicted value: ŷ_i = q₀ + Σ(q_factor × x_factor)
        y_hat_i = q0
        for factor in ['A', 'B', 'C', 'D', 'E', 'F', 'G']:
            x_factor = rep_row[factor]
            y_hat_i += q_factors[factor] * x_factor

        # Calculate error: e_ij = y_ij - ŷ_i
        error_ij = y_ij - y_hat_i
        error_squared = error_ij ** 2

        sse += error_squared
        errors.append(error_ij)

        print(f"{exp_num:<5} {rep_num:<5} {y_ij:>8.0f} {y_hat_i:>8.0f} {error_ij:>8.0f} {error_squared:>8.0f}")

    print("-" * 60)
    print(f"{'SSE':<5} {'':<5} {'':<10} {'':<10} {'':<10} {sse:>8.0f}")

    # Step 7: Verify decomposition SST = SS_model + SSE
    print(f"\n{'='*80}")
    print("SUM OF SQUARES DECOMPOSITION VERIFICATION")
    print(f"{'='*80}")

    print(f"SS_model (sum of all factor SS): {ss_model:.2f}")
    print(f"SSE (error): {sse:.2f}")
    print(f"SS_model + SSE: {ss_model + sse:.2f}")
    print(f"SST (total): {ss_total:.2f}")
    print(f"Difference: {abs(ss_total - (ss_model + sse)):.6f} (should be ≈ 0)")

    # Step 8: Calculate effect proportions 
    print(f"\n{'='*80}")
    print("EFFECT PROPORTIONS")
    print(f"{'='*80}")

    print(f"{'Factor':<8} {'SS_factor':<15} {'SST':<15} {'Effect %':<12} {'Conclusion':<20}")
    print("-" * 75)

    factor_effects = []
    for factor in ['A', 'B', 'C', 'D', 'E', 'F', 'G']:
        ss_factor = ss_factors[factor]
        effect_proportion = (ss_factor / ss_total) * 100

        if effect_proportion > 50:
            conclusion = "CRITICAL"
        elif effect_proportion > 10:
            conclusion = "IMPORTANT"
        elif effect_proportion > 1:
            conclusion = "MODERATE"
        else:
            conclusion = "NEGLIGIBLE"

        factor_effects.append((factor, effect_proportion, conclusion))

        print(f"{factor:<8} {ss_factor:>13.2f} {ss_total:>13.2f} {effect_proportion:>10.2f}% {conclusion:<20}")

    # Error proportion
    error_proportion = (sse / ss_total) * 100
    print(f"{'ERROR':<8} {sse:>13.2f} {ss_total:>13.2f} {error_proportion:>10.2f}% {'RANDOM VARIATION':<20}")

    print("-" * 75)
    print(f"{'TOTAL':<8} {ss_total:>13.2f} {ss_total:>13.2f} {'100.00%':>10} {'':<20}")

    print(f"\n{'='*80}")
    print("CONCLUSIONS AND RECOMMENDATIONS")
    print(f"{'='*80}")

    # Sort factors by effect proportion
    factor_effects.sort(key=lambda x: x[1], reverse=True)

    print(f"Ranked factors by importance:")
    for i, (factor, proportion, conclusion) in enumerate(factor_effects, 1):
        factor_info = FACTORS[factor]
        factor_type = "Main Effect" if factor in ['A', 'B', 'C'] else "Interaction"

        print(f"{i}. {factor} ({factor_info['name']}) - {factor_type}")
        print(f"   Effect proportion: {proportion:.2f}% - {conclusion}")

        if factor in ['A', 'B', 'C']:  # Main effects
            low_val = factor_info['levels'][-1]
            high_val = factor_info['levels'][1]
            effect_direction = "INCREASE" if effects[factor] > 0 else "DECREASE"
            print(f"   Recommendation: To {effect_direction} performance, use {high_val if effects[factor] > 0 else low_val}")
        else:  # Interactions
            confounding_map = {'D': 'A×B', 'E': 'A×C', 'F': 'B×C', 'G': 'A×B×C'}
            interaction = confounding_map.get(factor, 'Unknown')
            print(f"   Represents: {interaction} interaction effect")
        print()

    critical_factors = [f for f, p, c in factor_effects if c in ['CRITICAL', 'IMPORTANT']]
    negligible_factors = [f for f, p, c in factor_effects if c == 'NEGLIGIBLE']

    print(f"FINAL RECOMMENDATIONS:")
    print()

    if critical_factors:
        print(f"CRITICAL/IMPORTANT factors to optimize:")
        for factor in critical_factors:
            factor_info = FACTORS[factor]
            proportion = next(p for f, p, c in factor_effects if f == factor)
            print(f"  - {factor} ({factor_info['name']}): {proportion:.1f}% of variation")

    if negligible_factors:
        print(f"\nNEGLIGIBLE factors (can be ignored to reduce complexity):")
        for factor in negligible_factors:
            factor_info = FACTORS[factor]
            proportion = next(p for f, p, c in factor_effects if f == factor)
            print(f"  - {factor} ({factor_info['name']}): {proportion:.1f}% of variation")

    print(f"\nError accounts for {error_proportion:.1f}% of variation (random/measurement error)")

    # Return results in format expected by rest of code
    r_squared = ss_model / ss_total if ss_total > 0 else 0

    return {
        'ss_total': ss_total,
        'effects': effects,
        'contrasts': contrasts,
        'ss_factors': ss_factors,
        'ss_error': sse,
        'mse_pure_error': sse / (len(all_y_values) - n) if (len(all_y_values) - n) > 0 else 0,
        'df_pure_error': len(all_y_values) - n,
        'r_squared': r_squared,
        'y_mean': y_grand_mean,
        'effect_labels': {f: f"{FACTORS[f]['name']}" for f in FACTORS.keys()},
        'factor_effects': factor_effects,
        'error_proportion': error_proportion
    }

def generate_simple_report(results, output_file='results.txt'):
    """Generate streamlined results"""

    effects = results['effects']
    ss_factors = results['ss_factors']
    ss_total = results['ss_total']
    ss_error = results['ss_error']
    r_squared = results['r_squared']
    y_mean = results['y_mean']

    # Calculate SS_model
    ss_model = sum(ss_factors.values())

    content = f"""TigerBeetle Factorial Analysis Results
=====================================

Mean: {y_mean:.0f} tx/s
R²: {r_squared:.4f}

Sum of Squares:
SS_Total: {ss_total:.0f}
SS_Model: {ss_model:.0f}
SS_Error: {ss_error:.0f}

Factor Effects & Contributions:
Factor  Effect    SS_Factor    % of Total
A       {effects['A']:+8.0f}  {ss_factors['A']:12.0f}  {ss_factors['A']/ss_total*100:6.1f}%
B       {effects['B']:+8.0f}  {ss_factors['B']:12.0f}  {ss_factors['B']/ss_total*100:6.1f}%
C       {effects['C']:+8.0f}  {ss_factors['C']:12.0f}  {ss_factors['C']/ss_total*100:6.1f}%
D       {effects['D']:+8.0f}  {ss_factors['D']:12.0f}  {ss_factors['D']/ss_total*100:6.1f}%
E       {effects['E']:+8.0f}  {ss_factors['E']:12.0f}  {ss_factors['E']/ss_total*100:6.1f}%
F       {effects['F']:+8.0f}  {ss_factors['F']:12.0f}  {ss_factors['F']/ss_total*100:6.1f}%
G       {effects['G']:+8.0f}  {ss_factors['G']:12.0f}  {ss_factors['G']/ss_total*100:6.1f}%
Error   ----     {ss_error:12.0f}  {ss_error/ss_total*100:6.1f}%

Confounding Structure:
D = A×B (IOPS × Cache Size)
E = A×C (IOPS × Compaction)
F = B×C (Cache Size × Compaction)
G = A×B×C (Three-way interaction)
"""

    print(content)

    with open(output_file, 'w') as f:
        f.write(content)

    return output_file

def main():
    """Main execution function"""
    import argparse

    parser = argparse.ArgumentParser(description='TigerBeetle Fractional Factorial Analysis')
    parser.add_argument('--input', default='experimentsSSD.txt', help='Text file with experiment results (8 lines, 3 values per line)')
    args = parser.parse_args()

    print("TigerBeetle 2^(7-4) Factorial Analysis")
    print("="*40)

    # Load data and run analysis
    data, replication_data = load_experiment_data(args.input)
    results = calculate_effects_and_ssy(data, replication_data)

    # Generate streamlined results
    generate_simple_report(results)

    print(f"\n{'='*80}")
    print("ANALYSIS COMPLETE!")
    print(f"Analysis completed at: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    print("="*80)

if __name__ == "__main__":
    main()