{
  description = "Agent Notary Development Environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            nodejs_20
            nodePackages.pnpm
            postgresql
            redis
            jq
            git
          ];

          shellHook = ''
            echo "Agent Notary Development Environment"
            echo "====================================="
            echo ""
            echo "Available tools:"
            echo "  - Node.js $(node --version)"
            echo "  - pnpm $(pnpm --version)"
            echo "  - PostgreSQL (psql)"
            echo "  - Redis"
            echo ""
            echo "Quick start:"
            echo "  pnpm install           # Install dependencies"
            echo "  docker-compose up -d   # Start databases"
            echo "  pnpm dev              # Start development servers"
            echo ""
          '';
        };
      }
    );
}
