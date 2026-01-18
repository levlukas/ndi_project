# File Format Reference

## Test Vector File Format
**Location:** `test_vectors/tc_XX.txt`

Each line contains two space-separated integers:
```
input1 input2
```

**Example:**
```
5000 6345
32767 32767
2000 1340
```

Empty lines are skipped.

---

## Report File Format
**Location:** `simulation_results/tc_XX_report.txt`

Tab-separated values (one line per test vector):
```
in1	in2	out1	out2	exp1	exp2	PASS/FAIL
```

**Example:**
```
5000	6345	0	0	0	0	PASS
32767	32767	11345	123456	11345	123456	PASS
2000	1340	3340	10	3340	10	FAIL
```
