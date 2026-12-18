# Policies

These pages define how mlx-fortran is built, tested, and bound to MLX. If a plan conflicts with
a policy, follow the policy. Update a policy in the same change that alters it.
The [architecture principles](../specification/architecture_principles.md) explain
where the rules came from. For build commands, start with the
[developer setup guide](../../docs/guides/set_up_dev.md).

| Policy | What it covers |
| --- | --- |
| [Binding contract](../../docs/reference/binding_contract.md) | Array layout, indices, lifetime, transfers, errors, precision, and operation behavior. |
| [API compatibility](api_compatibility_policy.md) | What releases promise to callers and how breaking changes are announced. |
| [Backend consistency](backend_consistency_policy.md) | The shared Metal and CUDA implementation, permitted differences, and validation on both backends. |
| [Fortran](../../scripts/house/fortran_policy.md) | How Fortran is written in SIMPLE, XEMA and mlx-fortran. The file is the same in the three and lies in the folder they share. |
| [Compile time](compile_time_policy.md) | Build targets, compiler flags, module files, and imports. |
| [Test environment](test_environment_policy.md) | Test design, the fast gate, device selection, and expected failures. |
| [Toy examples](toy_example_policy.md) | How the scientific examples follow SIMPLE's interfaces, data, and ownership. |
