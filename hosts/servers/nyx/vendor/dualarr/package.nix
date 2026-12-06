{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_24,
  makeWrapper,
  ffmpeg-full,
  whisper-cpp,
}:

buildNpmPackage {
  pname = "dualarr";
  version = "0.3.0";

  src = fetchFromGitHub {
    owner = "jpjoseph12";
    repo = "dualarr";
    # No release tags yet; pin main at package.json 0.3.0.
    rev = "3d3a089abd68d10384d401e8fe1ec06ea492fcb0";
    hash = "sha256-cuqWd5SMdkwfw+iddc7/yjyCjyVXf537ifdAb++Q3/s=";
  };

  npmDepsHash = "sha256-MXN50JGREsBkbpQ7pIx0mVOM2JBxesfES7NvX7XIdnQ=";

  nodejs = nodejs_24;

  dontNpmBuild = true;

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    makeWrapper ${lib.getExe nodejs_24} "$out/bin/dualarr" \
      --add-flags "--disable-warning=ExperimentalWarning" \
      --add-flags "$out/lib/node_modules/dualarr/server/index.js" \
      --prefix PATH : ${lib.makeBinPath [ ffmpeg-full whisper-cpp ]} \
      --set-default FFMPEG_BIN ${ffmpeg-full}/bin/ffmpeg \
      --set-default WHISPER_BIN ${lib.getExe' whisper-cpp "whisper-cli"} \
      --set-default WHISPER_VERSION ${whisper-cpp.version}
  '';

  meta = {
    description = "Keeps anime in Sonarr in Japanese with subtitles, and swaps subbed releases for dual audio when the dub comes out";
    homepage = "https://github.com/jpjoseph12/dualarr";
    license = lib.licenses.mit;
    mainProgram = "dualarr";
    platforms = lib.platforms.linux;
    maintainers = [ ];
  };
}
