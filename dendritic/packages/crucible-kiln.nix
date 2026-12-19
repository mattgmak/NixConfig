{
  perSystem =
    { pkgs, ... }:
    let
      version = "0.1.0";
    in
    {
      packages.crucible-kiln = pkgs.python3Packages.buildPythonApplication {
        pname = "crucible-kiln";
        inherit version;
        format = "pyproject";

        src = pkgs.fetchFromGitHub {
          owner = "jaedync";
          repo = "crucible-kiln";
          rev = "0723f36fc4c362f3f64008a56b9d2f7fa11566e6";
          hash = "sha256-w3lYWD+LcQKLrw/b1424EOE0juI+RjKvy/QBakPbPmA=";
        };

        patches = [ ./crucible-kiln.patch ];

        build-system = with pkgs.python3Packages; [ setuptools ];
        dependencies = with pkgs.python3Packages; [ aiohttp ];

        doCheck = false;
        pythonImportsCheck = [ "kiln" ];

        meta = with pkgs.lib; {
          description = "Live inference dashboard and gateway for Crucible";
          homepage = "https://github.com/jaedync/crucible-kiln";
          license = licenses.asl20;
          mainProgram = "kiln";
        };
      };
    };
}
