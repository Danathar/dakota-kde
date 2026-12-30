# Add a package or file to the image

1. Package that Bluefin, GNOME or freedesktop-sdk already has: add a line
   under `depends` in `elements/custom/deps.bst`, for example
   `- freedesktop-sdk.bst:components/nano.bst`.
2. File: put it under `files/custom/` at its path in the image.
3. Program built from source: follow
   [the steps in the reference](../docs/reference.md#a-program-built-from-source),
   using `elements/custom/fastfetch.bst` as the model.
4. To see what would be built rather than downloaded, run `just check-cache`
   (needs podman).
5. Open a pull request. A comment on it lists what will build and how long
   that should take.
