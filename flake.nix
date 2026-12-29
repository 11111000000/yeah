{
  description = "Yeah — the pinned development toolchain of the Emacs agent harness";

  # Three inputs, no more: the stable release supplies the system libraries
  # and the explicit emacs30 compatibility command; the default Emacs comes
  # from the pinned newer release that carries xwidgets; the method comes
  # from the math-coding repository that builds it. Every other tool the
  # project needs is either an Emacs built-in, a shell script of this tree,
  # or one of these packages.
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    nixpkgs-xwidgets.url = "github:NixOS/nixpkgs/c4761e97a7a1219b83355ea42658cecc5f6d9b40";
    math-coding.url = "github:11111000000/math-coding";
  };

  outputs = { self, nixpkgs, nixpkgs-xwidgets, math-coding }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      pkgs-xwidgets = import nixpkgs-xwidgets { inherit system; };
      inherit (pkgs) lib;

      # The owner's desktop build carries xwidgets.  Emacs 30.2 from
      # nixos-25.11 refuses the WebKitGTK of this release; Emacs 31.1
      # lifts that bound and its xwidgets build is cached upstream.  The
      # rest of the shell stays on the stable release.
      emacs-xwidgets = pkgs-xwidgets.emacs31-gtk3;

      # The 30.2 compatibility stand remains explicit: the default emacs
      # command now names the xwidgets build, so a test that claims the
      # harness on Emacs 30 must not accidentally test 31.1.
      emacs30 = pkgs.writeShellScriptBin "emacs30" ''
        exec ${pkgs.emacs}/bin/emacs "$@"
      '';

      # The method binary, built by the flake of the math-coding
      # repository. scripts/dev finds it on PATH; MATHC overrides it.
      mathc = math-coding.packages.${system}.default;

      # The node of the plugin gate is the slim package of the major
      # version the plugin pins in CI: the same node and npm, without
      # the rest of the distribution.
      node = [
        pkgs.nodejs-slim_22
        (lib.getOutput "npm" pkgs.nodejs-slim_22)
        (lib.getOutput "corepack" pkgs.nodejs-slim_22)
      ];

      # The development loop of the kernel: Emacs, git and the plain
      # shell tools the scripts and the checks name. Nothing here is
      # a runtime dependency of Yeah: a user installs the package with
      # Emacs alone.
      core = with pkgs; [
        bash
        coreutils
        findutils
        gawk
        diffutils
        util-linux # flock, setsid
        git
        emacs-xwidgets
        emacs30
        xorg.xvfb
      ];

      # The tools of the picture: the frame server, the terminal, the
      # photograph, the diagrams and the headless browser of the demo
      # screenshots. They stay out of the default shell: a developer
      # that runs ERT and the byte-compilation does not pay for them.
      media = with pkgs; [
        xorg.xvfb
        xterm
        imagemagick
        plantuml
        chromium
      ];

      runDev = name: args:
        pkgs.writeShellScript name ''
          set -eu
          export PATH="${lib.makeBinPath (core ++ [ mathc ] ++ node)}:$PATH"
          # The flake source in the store is read-only and carries no .git:
          # the method runs in the checkout the caller stands in. Find its
          # root, so the app works from any directory of the tree.
          root="$PWD"
          while [ ! -x "$root/scripts/dev" ] && [ "$root" != "/" ]; do
            root="$(dirname "$root")"
          done
          if [ ! -x "$root/scripts/dev" ]; then
            echo "$name: run me from inside the Yeah checkout" >&2
            exit 2
          fi
          cd "$root"
          exec ./scripts/dev ${args} "$@"
        '';
    in
    {
      devShells.${system} = {
        default = pkgs.mkShell {
          name = "yeah-dev";
          packages = core ++ [ mathc ] ++ node;
          shellHook = ''
            echo "yeah dev shell" >&2
            echo "  emacs: $(emacs --version | head -1)" >&2
            echo "  mathc: $(mathc --version 2>/dev/null | head -1)" >&2
            echo "  node:  $(node --version)" >&2
          '';
        };

        checks = pkgs.mkShell {
          name = "yeah-checks";
          packages = core ++ [ mathc ] ++ node ++ media;
        };
      };

      apps.${system} = {
        map = {
          type = "app";
          program = "${runDev "yeah-map" "map"}";
        };
        gate-fast = {
          type = "app";
          program = "${runDev "yeah-gate-fast" "gate-fast"}";
        };
        gate = {
          type = "app";
          program = "${runDev "yeah-gate" "gate"}";
        };
      };

      packages.${system} = {
        emacs-xwidgets = emacs-xwidgets;
      };
    };
}
