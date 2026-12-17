{ buildGoModule }:

buildGoModule {
  pname = "home";
  version = "0.1.0";
  src = ./.;
  # standard library only
  vendorHash = null;
  env.CGO_ENABLED = 0;
  meta.mainProgram = "home";
}
