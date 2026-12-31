# Robustness evaluation

`robustness.jl` measures how well each hash in `ImageHashes.jl` recognizes an edited copy
of an image (positive pair) while telling different images apart (negative pair).

```bash
julia --project=eval -e 'using Pkg; Pkg.instantiate()'
julia --project=eval eval/robustness.jl                 # TestImages collection
julia --project=eval eval/robustness.jl path/to/images  # your own images
```

To evaluate a new hash, add a `name => (hash_function, distance_function)` entry to
`HASHES`; to add an edit, add a `name => image -> edited_image` entry to `EDITS`.

## Metrics

- **AUC**: probability that a positive pair has a smaller distance than a negative pair
  (1.0 is perfect, 0.5 is chance). It does not depend on any threshold.
- **TPR at 1% FPR**: fraction of edited copies detected when the threshold is chosen so
  that at most 1% of the different-image pairs are flagged as duplicates. Pairs are
  flagged when their distance is strictly below the threshold, so a coarse hash whose
  different images often collide (e.g. `color`, which only describes the color
  palette) gets a TPR of 0.

## Results

`julia --project=eval eval/robustness.jl` prints the AUC and TPR tables as markdown. With
the 23 TestImages the 1% FPR threshold is set by only 2 different-image pairs, so treat the
numbers as a smoke test and rerun on your own images.
