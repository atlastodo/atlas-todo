# The atlastodo.dev landing site: site/ is a dependency-free Dart package whose bin/build.dart
# renders the pages to static HTML. Served as-is (the deployment's nginx root).
{
  lib,
  stdenvNoCC,
  dart,
}:

stdenvNoCC.mkDerivation {
  pname = "atlas-todo-site";
  version = (lib.importTOML ../../Cargo.toml).workspace.package.version or "0";
  src = lib.fileset.toSource {
    root = ../../site;
    fileset = lib.fileset.unions [
      ../../site/bin
      ../../site/lib
      ../../site/static
      ../../site/test
      ../../site/pubspec.yaml
    ];
  };
  nativeBuildInputs = [ dart ];
  # No packages: relative imports only, so neither pub nor the network is needed.
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    dart run test/site_test.dart
    dart bin/build.dart "$out"
    runHook postBuild
  '';
  dontInstall = true;
  meta = {
    description = "The atlastodo.dev landing site";
    license = lib.licenses.agpl3Only;
  };
}
