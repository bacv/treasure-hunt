{
  description = "Glassworks: a treasure hunt in an abandoned glass factory, for Logos Basecamp";

  nixConfig = {
    extra-substituters = [ "https://cache.nix.logos.co/public" ];
    extra-trusted-public-keys = [ "public:zaDAOkd+E3cQyFm9J7qejQYd9HoLJc1SJvnk68hNWeI=" ];
  };

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    delivery_module.url = "github:logos-co/logos-delivery-module/c35b100c7837d4ba4b4b324097fd28bbe70ac2ca";
  };

  outputs = inputs@{ logos-module-builder, ... }:
    let
      version = "4.8-stable";
      release = {
        aarch64-linux = { file = "linux.arm64"; sha512 = "c137be7214ece88592209cb92d9b6e23c841941a2ddd919469232cff6acd284d9122cdec958bc791277da62b0520d828c370894601cbffc087054bcfa90a289c"; };
        x86_64-linux = { file = "linux.x86_64"; sha512 = "3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b"; };
        aarch64-darwin = { file = "macos.arm64"; sha512 = "3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5"; };
        x86_64-darwin = { file = "macos.x86_64"; sha512 = "17bfb243272f764d2b29e3748f102ea9a4115b8f2dd40d88b951415b996d158b70dd79f9df3236bab06084ae06123e5374b098a4f84e6b070904f17c9e9eb5f8"; };
      };
      godot = pkgs: system:
        pkgs.runCommand "godot-${version}" {
          nativeBuildInputs = [ pkgs.unzip ];
          zip = pkgs.fetchurl {
            url = "https://github.com/godotengine/godot/releases/download/${version}/Godot_v${version}_${release.${system}.file}.zip";
            inherit (release.${system}) sha512;
          };
        } ''
          mkdir $out
          unzip -q $zip -d $out
          if [ ! -d $out/Godot.app ]; then
            mv $out/Godot_v* $out/godot
            chmod 755 $out/godot
          fi
        '';
      pack = pkgs: system: project:
        pkgs.runCommand "glassworks-pck" {
          nativeBuildInputs = pkgs.lib.optional pkgs.stdenv.isLinux pkgs.patchelf;
        } ''
          export HOME=$TMPDIR XDG_DATA_HOME=$TMPDIR/data XDG_CONFIG_HOME=$TMPDIR/config XDG_CACHE_HOME=$TMPDIR/cache
          cp -r ${godot pkgs system} runtime
          cp -r ${project} project
          chmod -R u+w runtime project
          engine=runtime/godot
          if [ -d runtime/Godot.app ]; then
            engine=runtime/Godot.app/Contents/MacOS/Godot
          else
            patchelf --set-interpreter "$(cat ${pkgs.stdenv.cc}/nix-support/dynamic-linker)" --set-rpath ${pkgs.lib.makeLibraryPath [ pkgs.stdenv.cc.cc pkgs.fontconfig pkgs.libGL ]} $engine
          fi
          $engine --headless --path project --import
          mkdir $out
          $engine --headless --path project --export-pack game $out/game.pck
          test -s $out/game.pck
          test -s project/light/volume.json
        '';
      sherpa = "https://github.com/k2-fsa/sherpa-onnx";
      speech = {
        aarch64-linux = { file = "linux-aarch64-shared-cpu"; sha256 = "1d2aa0aa974438cca101bb7cbf54995bf305ac0f6992d058f2b3fe29b5c2008c"; loader = "/lib/ld-linux-aarch64.so.1"; };
        x86_64-linux = { file = "linux-x64-shared"; sha256 = "aa6c181dc00285bb56ad0c9d7dcce77e536d44e265f96cb87da29cc8761ab242"; loader = "/lib64/ld-linux-x86-64.so.2"; };
        aarch64-darwin = { file = "osx-arm64-shared"; sha256 = "9a4eed2cc5315d1de1edd5bba8c826605f1c2e319410c50c900f1b5df172751c"; };
        x86_64-darwin = { file = "osx-x64-shared"; sha256 = "eeec93f462987619adfa83799fecf81c7a919566909948f2bbfc241fba706397"; };
      };
      voice = pkgs: system:
        let
          kit = speech.${system};
          engine = pkgs.fetchurl { url = "${sherpa}/releases/download/v2.0.4/sherpa-onnx-v2.0.4-${kit.file}-lib.tar.bz2"; inherit (kit) sha256; };
          header = pkgs.fetchurl { url = "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.4/sherpa-onnx/c-api/c-api.h"; sha256 = "584fab7e0a2e5efc2655fcf181f5949bf2fb506fbec0994c042cdf57b3ed277b"; };
          model = pkgs.fetchurl { url = "${sherpa}/releases/download/tts-models/kokoro-int8-multi-lang-v1_0.tar.bz2"; sha256 = "72c347230107ef8a31098ec4d468a605244beef5f1ed00db97efa13518800653"; };
        in
        pkgs.stdenv.mkDerivation {
          name = "glassworks-voice";
          dontUnpack = true;
          dontFixup = true;
          nativeBuildInputs = [ pkgs.python3 ] ++ pkgs.lib.optional pkgs.stdenv.isLinux pkgs.patchelf;
          installPhase = ''
            mkdir -p engine model $out
            tar -xjf ${engine} -C engine --strip-components=1
            tar -xjf ${model} -C model --strip-components=1
            cp ${header} c-api.h
            cp engine/lib/libsherpa-onnx-c-api.* engine/lib/libonnxruntime.* $out/
            cp model/model.int8.onnx model/tokens.txt model/LICENSE $out/
            chmod -R u+w $out
            python3 ${./tools/lexicon.py} model $out
            $CC -O2 -Wall -I . -o $out/mouth ${./voice/mouth.c} -L $out -lsherpa-onnx-c-api \
              ${if pkgs.stdenv.isDarwin then "-Wl,-rpath,@loader_path" else "-Wl,-rpath,'$ORIGIN' -Wl,--allow-shlib-undefined"}
            printf '1\t3\t%s\thəlˈO, ðɪs ɪz ðə ɡlˈæswˌɜɹks spˈikɪŋ.\n' "$PWD/try.wav" > try.txt
            ${if pkgs.stdenv.isDarwin then "" else "LD_LIBRARY_PATH=${pkgs.lib.makeLibraryPath [ pkgs.stdenv.cc.cc ]}"} $out/mouth $out 3 < try.txt | tee said.txt
            grep -q "^made 1 " said.txt
            test -s try.wav
            ${if pkgs.stdenv.isDarwin then "otool -L $out/mouth" else "patchelf --set-interpreter ${kit.loader} --set-rpath '$ORIGIN' $out/mouth"}
          '';
        };
      game = logos-module-builder.lib.mkLogosModule {
        src = ./module;
        configFile = ./module/metadata.json;
        flakeInputs = inputs;
        postFixup = { pkgs, system }: ''
          mkdir -p $out/lib/game
          cp -R ${godot pkgs system}/. $out/lib/game/
          cp ${pack pkgs system ./game}/game.pck $out/lib/game/
          cp ${./game/hunt.json} $out/lib/game/hunt.json
          cp -R ${voice pkgs system} $out/lib/game/voice
          chmod -R u+w $out/lib/game
        '';
      };
      app = logos-module-builder.lib.mkLogosQmlModule {
        src = ./app;
        configFile = ./app/metadata.json;
        flakeInputs = inputs // { treasure_hunt = game; };
      };
    in
    {
      packages = builtins.mapAttrs (system: p: p // {
        module = game.packages.${system}.install;
        module-portable = game.packages.${system}.install-portable;
        module-lgx = game.packages.${system}.lgx;
        module-lgx-portable = game.packages.${system}.lgx-portable;
      }) app.packages;
      inherit (app) apps devShells;
    };
}
