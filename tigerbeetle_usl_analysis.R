
library(usl)

lines <- readLines("replica_scaling_results_summary.txt")

replicas <- numeric(0)
throughput <- numeric(0)
latency_p50 <- numeric(0)
latency_p99 <- numeric(0)

for (line in lines) {
  if (grepl("^==== [0-9]+ replicas ====", line)) {
    N <- as.numeric(sub("^==== ([0-9]+) replicas ====", "\\1", line))
    replicas <- c(replicas, N)
  }
  if (grepl("^load accepted = [0-9]+ tx/s", line)) {
    X <- as.numeric(sub("^load accepted = ([0-9]+) tx/s", "\\1", line))
    throughput <- c(throughput, X)
  }
  if (grepl("^batch latency p50 += +[0-9]+ ms", line)) {
    L_p50 <- as.numeric(sub("^batch latency p50 += +([0-9]+) ms", "\\1", line))
    latency_p50 <- c(latency_p50, L_p50)
  }
  if (grepl("^batch latency p99 += +[0-9]+ ms", line)) {
    L_p99 <- as.numeric(sub("^batch latency p99 += +([0-9]+) ms", "\\1", line))
    latency_p99 <- c(latency_p99, L_p99)
  }
}

if (length(replicas) != length(throughput)) stop("Mismatch in replicas vs throughput length")
if (length(replicas) != length(latency_p50)) stop("Mismatch in replicas vs latency_p50 length")
if (length(replicas) != length(latency_p99)) stop("Mismatch in replicas vs latency_p99 length")

data <- data.frame(N = replicas, X = throughput, L_p50 = latency_p50, L_p99 = latency_p99)

fit_usl <- usl(X ~ N, data)
cat("=== Full USL Model (σ + κ) ===\n")
print(summary(fit_usl))

coefs <- coef(fit_usl)
names(coefs) <- c("σ", "κ", "λ")
cat("\nFitted parameters:\n")
print(coefs)

p50_poly <- lm(log(L_p50) ~ log(N), data = data)
p99_poly <- lm(log(L_p99) ~ log(N), data = data)

replica_range <- seq(1, max(data$N), length.out = 100)
p50_trend <- exp(predict(p50_poly, newdata = data.frame(N = replica_range)))
p99_trend <- exp(predict(p99_poly, newdata = data.frame(N = replica_range)))

p50_slope <- coef(p50_poly)[2]
p50_intercept <- coef(p50_poly)[1]
p99_slope <- coef(p99_poly)[2]
p99_intercept <- coef(p99_poly)[1]

cat("P50 Latency Trend: L =", exp(p50_intercept), "* N^", p50_slope, "\n")
cat("P99 Latency Trend: L =", exp(p99_intercept), "* N^", p99_slope, "\n")


png("tigerbeetle_usl_fit.png", width=800, height=1000)

par(mfrow=c(2,1))

ylim_max <- max(data$X, fitted(fit_usl)) * 1.1
plot(data$N, data$X, main="TigerBeetle Replica Scaling (USL Fit)",
     xlab="Replicas", ylab="Throughput (tx/s)", ylim=c(0, ylim_max),
     pch=19, col="red", xlim=c(0, max(data$N)))
lines(data$N, fitted(fit_usl), col="blue", lwd=2)
legend("topright", legend=c("Observed", "USL Fit"),
       col=c("red", "blue"), pch=c(19, NA), lty=c(NA, 1), lwd=c(NA, 2))

latency_ylim_max <- max(data$L_p99) * 1.1
plot(data$N, data$L_p50, main="TigerBeetle Batch Latency",
     xlab="Replicas", ylab="Latency (ms)", 
     pch=17, col="darkgreen", xlim=c(0, max(data$N)), ylim=c(0, latency_ylim_max))

points(data$N, data$L_p99, pch=15, col="purple")

lines(replica_range, p50_trend, col="darkgreen", lty=2, lwd=2)
lines(replica_range, p99_trend, col="purple", lty=2, lwd=2)

legend("topleft", 
       legend=c("p50 Latency", "p99 Latency", "p50 Trend", "p99 Trend"),
       col=c("darkgreen", "purple", "darkgreen", "purple"),
       pch=c(17, 15, NA, NA),
       lty=c(NA, NA, 2, 2),
       lwd=c(NA, NA, 2, 2))

dev.off()
cat("\nPlot saved as: tigerbeetle_usl_fit.png\n")
