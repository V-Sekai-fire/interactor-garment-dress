# CHANGELOG: the frontier-learning record

Each iteration: what changed, the success over the training bodies (or the held-out validation bodies), and whether the change stayed.

## Iteration 0 (training): Baseline with the preflight and postflight

Success 0 of 85 (preflight clear 24, postflight clear 52, all gates 0, judge mean 0.00 on the bodies that pass the gates, pass at 6). Frontier levels: none. Per level s/n: g0-a0.5-w0 0/7, g0-a0.5-w0.5 0/7, g0-a0.5-w1 0/7, g0-a0.75-w0 0/7, g0-a0.75-w0.5 0/7, g0-a0.75-w1 0/7, g1-a0.5-w0 0/7, g1-a0.5-w0.5 0/7, g1-a0.5-w1 0/7, g1-a0.75-w0 0/7, g1-a0.75-w0.5 0/7, g1-a0.75-w1 0/7, reference 0/1.

## Iteration 1 (training): Sleeves sized from every arm vertex beside them, over each ring's whole stretch

Success 0 of 85 (preflight clear 56, postflight clear 33, all gates 0, judge mean 0.00 on the bodies that pass the gates, pass at 6). Frontier levels: none. Per level s/n: g0-a0.5-w0 0/7, g0-a0.5-w0.5 0/7, g0-a0.5-w1 0/7, g0-a0.75-w0 0/7, g0-a0.75-w0.5 0/7, g0-a0.75-w1 0/7, g1-a0.5-w0 0/7, g1-a0.5-w0.5 0/7, g1-a0.5-w1 0/7, g1-a0.75-w0 0/7, g1-a0.75-w0.5 0/7, g1-a0.75-w1 0/7, reference 0/1.

Not kept: preflight clear rose 24 to 56, but postflight clear fell 52 to 33 (the bigger sleeves and their arm channel cut the bodice at the bust), so the generator change is reverted; the preflight keeps its inscribed-radius fix.
