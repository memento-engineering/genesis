# What a provider costs on the tree, and what merging a chain would save

Measured on 2026-12-27. The question is whether the providers of a `MultiProvider` should be merged
into fewer elements, as `provider` 6.1.6 does.

**Recommendation: leave the chain as it is.** The merge saves one element and about a sixth of a
microsecond per provider at mount. The measurement found a larger cost elsewhere: since a provider
is one element it takes three to four times as long to mount as before, because it looks for the
tree's binding when it mounts. Moving that lookup to the moment it is needed saves about four times
what the merge does. The decision is the owner's.

## Setup

- Apple M3 Ultra (28 cores, macOS 27.3), shared with other work: a load of about 7 during the runs.
- Dart 3.14.3, compiled ahead of time.
- "Before" is `cc135d3`, the commit before `Provider` moved onto `InheritedProvider`. "After" is
  `1aaf4ef`, the first commit with `MultiProvider`.
- All trees are mounted on a `BuildOwner` with no binding.
- Every time is in microseconds: the median of 41 runs after 15 that are thrown away, and in
  brackets the 10th and the 90th percentile. Each program ran three times, and the tables show the
  middle of the three medians, with the spread of that run.

From the root of a clean checkout, after `dart pub get`:

```bash
dart compile exe -o /tmp/one docs/evidence/provider-cost/one.dart && /tmp/one
dart compile exe -o /tmp/chain docs/evidence/provider-cost/chain.dart && /tmp/chain
```

For "before", copy `harness.dart` and `one.dart` into a worktree at `cc135d3` and run the first
line there. For "with the patch", run `git apply docs/evidence/provider-cost/binding-at-delivery.patch`
first.

## One provider

| Measured | Before: `cc135d3` | After: `1aaf4ef` | After, with the patch |
|---|---|---|---|
| Elements | 2 (`_ProviderElement`, `_ProviderInheritedElement`) | 1 (`InheritedProviderElement`) | 1 |
| `State` objects | 1 `State` | 1 `InheritedProviderState` | 1 |
| `create:`, mount 10,000, 100 chains of 100 | 2002 (1965 to 8191) | 8335 (6933 to 8722) | 1181 (1071 to 2458) |
| `create:`, mount 10,000, 1,000 chains of 10 | 2043 (1857 to 7440) | 5730 (4843 to 5914) | 1185 (1146 to 2063) |
| `create:`, mount 10,000, 10,000 beside each other | 6122 (2261 to 10719) | 8214 (5238 to 10363) | 4890 (1858 to 8063) |
| `create:`, unmount 10,000, 100 chains of 100 | 1326 (1289 to 1787) | 855 (781 to 971) | 956 (881 to 2828) |
| `create:`, unmount 10,000, 1,000 chains of 10 | 1199 (1069 to 5524) | 974 (879 to 1142) | 1113 (885 to 3584) |
| `create:`, unmount 10,000, 10,000 beside each other | 1429 (1179 to 7620) | 1072 (1046 to 4107) | 1061 (1029 to 5242) |
| `.value`, mount 10,000, 100 chains of 100 | 1910 (1675 to 10046) | 7206 (6912 to 8443) | 1279 (1261 to 1807) |
| `.value`, mount 10,000, 1,000 chains of 10 | 1836 (1739 to 10163) | 5825 (4939 to 7276) | 1402 (1385 to 2699) |
| `.value`, mount 10,000, 10,000 beside each other | 5681 (2045 to 8800) | 8001 (5380 to 11123) | 4885 (2007 to 6876) |
| `.value`, unmount 10,000, 100 chains of 100 | 1220 (1200 to 8931) | 1016 (894 to 2945) | 936 (821 to 2470) |
| `.value`, unmount 10,000, 1,000 chains of 10 | 1171 (1163 to 2161) | 950 (809 to 1269) | 1031 (891 to 2669) |
| `.value`, unmount 10,000, 10,000 beside each other | 1331 (1244 to 6539) | 1130 (1026 to 6245) | 1075 (1030 to 4828) |
| Change of value, 1 dependent | 0.74 (0.70 to 0.77) | 0.82 (0.81 to 0.83) | 0.82 (0.82 to 0.84) |
| Change of value, 100 dependents | 40.4 (39.1 to 40.6) | 40.3 (40.0 to 41.1) | 40.8 (39.9 to 42.7) |
| Change of value, 10,000 dependents | 4015 (3930 to 4073) | 4017 (3952 to 4365) | 4012 (3955 to 4432) |

- **Mounting got slower.** `InheritedProviderElement.mount` calls `TreeBinding.above`, which walks
  from the provider to the root of the tree. The patch makes the same call when a change is
  delivered, and nowhere else. With it, mounting is faster than before the change, and the 1,098
  tests of `packages/tree` pass.
- The walk is paid on every mount. With a binding it ends at the binding's own element, which is
  above the root, so it is as long there.
- Unmounting is faster, by about a fifth to a third in the chains.
- A change of value costs the same for 100 dependents and more, where the work is in the
  dependents. For one dependent it costs 0.08 µs more, with the patch and without.
- One chain of 10,000 was asked for and cannot be measured: mounting recurses, and the stack
  overflows on both commits. The 10,000 are measured in the three shapes shown.
- The rows "beside each other" also mount 10,000 leaves, and their spread is wide because the
  garbage collector runs in some of the runs and not in others. No conclusion here rests on them.

## A chain

Today each provider in a chain is two elements, the chain's hook and its own, and the chain is one
more. In the prototype (`MergedProviders` in `chain.dart`) a provider's own element is the link.

`Provider` keeps its configuration private, so the prototype has a provider of its own with the
same element. The rows "`MultiProvider`" and "Merged prototype" use that provider and differ in the
chain alone. The row "`MultiProvider` of `Provider.value`" is what a user has today.

| Chain | Providers | Elements | Mount | Unmount | Rebuild, unchanged list |
|---|---|---|---|---|---|
| `MultiProvider` of `Provider.value` | 1 | 3 | 0.83 (0.82 to 1.17) | 0.40 (0.35 to 0.99) | 0.46 (0.45 to 0.47) |
| `MultiProvider` | 1 | 3 | 0.70 (0.70 to 1.12) | 0.41 (0.37 to 0.89) | 0.33 (0.33 to 0.35) |
| Merged prototype | 1 | 2 | 0.66 (0.65 to 1.06) | 0.36 (0.35 to 0.75) | 0.33 (0.32 to 0.33) |
| `MultiProvider` of `Provider.value` | 10 | 21 | 7.02 (6.60 to 7.04) | 1.67 (1.58 to 1.75) | 2.80 (2.78 to 2.83) |
| `MultiProvider` | 10 | 21 | 5.69 (5.37 to 7.43) | 1.59 (1.46 to 1.79) | 1.68 (1.67 to 1.70) |
| Merged prototype | 10 | 11 | 5.01 (4.63 to 5.06) | 1.27 (1.12 to 1.31) | 1.28 (1.27 to 1.30) |
| `MultiProvider` of `Provider.value` | 100 | 201 | 98.9 (97.8 to 99.7) | 14.4 (14.1 to 14.6) | 26.3 (25.3 to 26.6) |
| `MultiProvider` | 100 | 201 | 87.7 (86.6 to 88.5) | 14.5 (14.2 to 14.8) | 15.9 (14.2 to 16.1) |
| Merged prototype | 100 | 101 | 71.5 (71.1 to 72.6) | 8.83 (8.75 to 9.16) | 11.2 (11.1 to 11.2) |

With the patch, so without the walk at mount:

| Chain | Providers | Elements | Mount | Unmount | Rebuild, unchanged list |
|---|---|---|---|---|---|
| `MultiProvider` of `Provider.value` | 1 | 3 | 0.46 (0.44 to 0.93) | 0.40 (0.36 to 0.89) | 0.46 (0.43 to 0.52) |
| `MultiProvider` | 1 | 3 | 0.35 (0.34 to 0.78) | 0.39 (0.38 to 0.80) | 0.33 (0.33 to 0.35) |
| Merged prototype | 1 | 2 | 0.31 (0.28 to 0.99) | 0.35 (0.35 to 0.35) | 0.32 (0.32 to 0.35) |
| `MultiProvider` of `Provider.value` | 10 | 21 | 3.12 (3.11 to 3.17) | 1.64 (1.61 to 1.70) | 2.76 (2.75 to 2.78) |
| `MultiProvider` | 10 | 21 | 2.03 (2.02 to 2.06) | 1.64 (1.62 to 1.67) | 1.70 (1.69 to 1.72) |
| Merged prototype | 10 | 11 | 1.35 (1.34 to 1.37) | 1.27 (1.25 to 1.31) | 1.29 (1.28 to 1.30) |
| `MultiProvider` of `Provider.value` | 100 | 201 | 29.9 (29.6 to 30.5) | 14.3 (14.1 to 14.5) | 26.2 (26.0 to 26.5) |
| `MultiProvider` | 100 | 201 | 18.8 (18.6 to 19.0) | 14.2 (14.1 to 14.4) | 16.0 (15.9 to 16.5) |
| Merged prototype | 100 | 101 | 11.3 (11.3 to 11.5) | 8.69 (8.60 to 8.85) | 11.1 (11.1 to 11.3) |

## The saving

| Per provider, chain of 100 | Today | Merged | Saved by the merge |
|---|---|---|---|
| Elements | 2 | 1 | 1 |
| Mount | 0.88 µs | 0.71 µs | 0.16 µs |
| Unmount | 0.14 µs | 0.09 µs | 0.06 µs |
| Rebuild, unchanged list | 0.16 µs | 0.11 µs | 0.05 µs |
| Mount, with the patch | 0.19 µs | 0.11 µs | 0.07 µs |

- The prototype folds copies of the providers around the child, as `provider` does. So each
  provider is given a new configuration in every rebuild of the chain, and its `didUpdateComponent`
  runs. Today the chain keeps the user's own instance. A merge in the library would have to keep the
  rules a chain has now: what a key on a provider names, and that a provider that a `GlobalKey`
  moves takes its place in a new chain. The prototype does not test these.
- An application with 20 providers would save about 3 µs when it mounts and 1 µs in each rebuild
  of the chain from above. A rebuild that keeps the `MultiProvider` instance costs nothing today.

## Not measured

Memory, a tree under a binding, a chain that mixes providers with other links, and the proxy
providers and `StateNotifierProvider`, which were not on `InheritedProvider` at this commit.
