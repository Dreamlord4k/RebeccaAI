# Math runtime third-party notices

The optional MATH1 runtime is downloaded by `scripts/fetch-math-runtime.sh` and
packaged into `RebeccAI.app/Contents/Resources/math-runtime`. It is not loaded
from the system Python and is not used when the runtime is absent.

- CPython 3.13.18 (python-build-standalone 20261026): Python Software Foundation
  License; the standalone build files are MPL-2.0. <https://www.python.org/>
- SymPy 1.14.0: BSD-3-Clause. <https://www.sympy.org/>
- mpmath 1.4.1: BSD-3-Clause. <https://mpmath.org/>

The wheel/site-packages license files are kept inside the packaged runtime.
Pinned URLs and SHA256 values are in `scripts/fetch-math-runtime.sh`.
