{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_24,
  makeWrapper,
}:

buildNpmPackage {
  pname = "courarr";
  version = "1.3.0";

  src = fetchFromGitHub {
    owner = "jpjoseph12";
    repo = "courarr";
    # main is ahead of latest tag v1.2.0; pin package.json 1.3.0.
    rev = "3fde51e9d75c7be6630775ec1eae9e212e2a7820";
    hash = "sha256-N1vk+Ur5JdtfQUy93bCJRWf5cMlVq7ADQogEevtnLC8=";
  };

  npmDepsHash = "sha256-vWBgTSTf1zwba6z/QRCkzc56NzZrNMQi+4ktTSZLx0A=";

  nodejs = nodejs_24;

  dontNpmBuild = true;

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    makeWrapper ${lib.getExe nodejs_24} "$out/bin/courarr" \
      --add-flags "--disable-warning=ExperimentalWarning" \
      --add-flags "$out/lib/node_modules/courarr/server/index.js"
  '';

  meta = {
    description = "Auto-updating Sonarr and Radarr lists: seasonal anime from AniList, TV and movies from TMDB";
    homepage = "https://github.com/jpjoseph12/courarr";
    license = lib.licenses.mit;
    mainProgram = "courarr";
    platforms = lib.platforms.linux;
    maintainers = [ ];
  };
}
