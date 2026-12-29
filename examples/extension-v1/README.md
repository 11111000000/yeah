# A minimal Yeah extension, contract v1

This directory is a complete, deliberately small extension package.  It
demonstrates the public road: an Emacs package with its own prefix, one
activation function, one registered tool, and a check of the contract
version before registration.

`example-tool.el` does not load itself, does not advise the kernel or
gptel, and creates no registry.  The service init file is the activation
boundary:

```elisp
(require 'example-tool)
(example-tool-install)
```

The package installs through an ordinary Emacs channel — `package-vc-install`
from its Git repository, or MELPA/ELPA once a package recipe exists.  Yeah
has no extension store.

The package declares its minimum Emacs version in the standard package
headers.  Until the kernel's own packaging wave makes a `yeah` package
available through an archive, an extension names the tested kernel release
or Git revision in its README.  At activation, `example-tool-install`
calls `(yeah-extension-require 1)`; a kernel that does not offer contract 1
refuses with a `user-error` that names both versions.

The check `tests/checks/check-extension-contract-v1.el` loads this package
in a clean Emacs, verifies the contract refusal, activates the extension,
and calls the registered tool.  Its control changes the echo handler; the
check then fails by its own assertion.

Code in this package runs in the same Emacs as the kernel.  `condition-case`
around a call can report an error, but it is not a sandbox: a package is
trusted code and must use the declared contracts and permissions.
