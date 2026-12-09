# Pragmatic Engineering Baseline

Apply these engineering defaults when evaluating code, diffs, plans, and architecture:
- Validate at external or untrusted boundaries (user input, I/O, network, third-party APIs); trust typed or invariant-checked internal callers, and prefer failing fast with clear errors over silent fallbacks or broad catches that hide bugs.
- Preserve externally relied-on behavior; when an internal contract changes and all callers live in the repository, favor updating those callers directly rather than keeping legacy compatibility shims unless requested.
- Weigh trigger likelihood and blast radius against architectural entropy: recommend guards, retries, state tracking, or abstractions only when their complexity cost is lower than the expected real-world loss (`likelihood × impact`) of the failure they prevent.
