---
name: Bug report
about: A result that is wrong, a stop or a failure that should not happen, or a message that does not help.
labels: bug
---

<!-- The three texts below come from the library itself: print them from the program that shows the bug, run on
     the machine where it happens. -->

**What happened, and what you expected**

**The smallest program that shows it** (the operations, shapes, dtypes and the device; a program others can
compile against the installed package)

```fortran
```

**The build and the runtime**

- `mlxf_build_description()`:
- `mlxf_runtime_description()`:

**The error**

- the text of `mlx_last_error()` (and `mlx_last_error_class()`), or the message of the stop (`mlxf: <procedure>:
  ...`) with the exit status:

**The machine** (chip, memory, operating system, the Fortran compiler if it is not the one the build description
names)
