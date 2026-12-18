# Strata's own Qwen4-35B-A3B "Ultra" build: the .strata file, the PLE n-gram table, the MTP draft
# layer and the tokenizer, all pinned from the strata-engine/Qwen4-35B-A3B-Strata repository at the
# revision setup.py's pins (strata_control/qwen4_family.py FILES / TOKENIZER_FILES) name.
#
# One by-name package per build, so a build is a package: services.strata.model takes one, and switching
# build costs the engines, the image readers and the server nothing. Unlike the GGUF lines this package
# runs no pack: strata-q4-lite reads the .strata file in place (--model), the PLE table with
# --ple-gguf and the MTP sidecar through the config's qwen4_mtp key. The tokenizer is the one derived
# step: the four published HF files (tokenizer-hf/) are converted at build time by
# tools/strata_tokenizer.py's extract_hf (pre "qwen35"), exactly what setup.py's qwen4_tokenizer_dir runs,
# into the tokenizer/ dir serve reads (vocab.json, merges.txt, token_type.json, the converted
# tokenizer.json, chat_template.jinja).
#
# The output is one link, so the payload stays in its own store path and the assembly can point at it:
#   shards/   the files under their local names, plus the converted tokenizer/ beside them (the config's
#             "tokenizer" names models/<size>/tokenizer, resolved through this link)
#
# What the assembly needs is in passthru.strata: the size, the local file names, the model_name the API
# reports, and the first engine version that can read the file.

{
  lib,
  runCommand,
  linkFarm,
  fetchurl,
  python3,
  strataTools,
}:
let
  # The Hugging Face repository qwen4-sources.json names as the default source, and the revision the
  # FILES pins were taken at (the current `sha` of main).
  repo = "strata-engine/Qwen4-35B-A3B-Strata";
  rev = "7075570aadec5c33168c9295521d032bc2b83c48"; # 2026-12-10
  size = "qwen4-35b-a3b-ultra";
  hf =
    name: sha256:
    fetchurl {
      url = "https://huggingface.co/${repo}/resolve/${rev}/${name}";
      inherit sha256;
    };

  # The Ultra tier is published under its own name (qwen4_family.REMOTE_NAMES renames only the v3
  # Compact and Balanced files and the PTQ sidecar); the pins below are the files' LFS sha256s.
  modelFile = "Qwen4-35B-A3B-Ultra.strata";
  model = hf modelFile "63c6473c4e561457590e9b209ad6b0366011a60fdec12f6d74781e2bb2205438"; # 28,078,309,376 B
  # The PLE n-gram table, shared by all three builds. setup.py's default for a .strata tier is the Q4 one
  # (qwen4_family.DEFAULT_PLE).
  pleFile = "Qwen4-35B-A3B-PLE-Q4.gguf";
  ple = hf pleFile "2d98fe1c307fa80497dfc5e10ac47afddee0154a210f420431fe51831cda2c60"; # 11,520,226,288 B
  # The MTP draft sidecar, published under its PTQ name.
  mtpRemote = "Qwen4-35B-A3B-MTP-ptq-e45bb9529f2e.strata";
  mtpFile = "Qwen4-35B-A3B-MTP.strata";
  mtp = hf mtpRemote "33251c4b0d37c7f1daae070c85d27636310a097a7353f5595f6e9114a4632248"; # 375,226,368 B

  # The tokenizer folder of the repo (Q4-INTAKE's copies of Qwen/Qwen4-35B-A3B's tokenizer-compat/),
  # under their published names in a tokenizer-hf/ folder, as published.
  tokenizerRawFiles = {
    "tokenizer.json" =
      hf "tokenizer/tokenizer.json" "acfb8b5f1aefe5b6705cb33f4bd82e0525efcd6c26658f26a15397696983262e";
    "tokenizer_config.json" =
      hf "tokenizer/tokenizer_config.json" "316eca8075beddb07a7b31357de252d0a208b9e550d44ec723459e46c8dafda9";
    "chat_template.jinja" =
      hf "tokenizer/chat_template.jinja" "33d8fe1cbc49b3320af4afe54b00b9cb14dbf26745e2284fa601bbf46eb958e0";
    "generation_config.json" =
      hf "tokenizer/generation_config.json" "fd7aeda4b1c5c23c80381ab32a06bde66a1da9a0266a3ae75eff7395c83a09fc";
  };
  tokenizerHf = linkFarm "strata-tokenizer-hf-${size}" (
    lib.mapAttrsToList (name: path: {
      name = "tokenizer/${name}";
      inherit path;
    }) tokenizerRawFiles
  );

  # Python for the tokenizer conversion: strata_tokenizer.py needs only the regex module.
  toolsPython = python3.withPackages (p: [ p.regex ]);

  # stdenv `source`s every bare file in buildInputs (its "setup hook" mechanism), so the payload enters as a
  # linkFarm directory, never as bare paths. The interpolation into linkFarm's script is what makes them
  # dependencies of this derivation; the build sandbox resolves the links through to them.
  shards = linkFarm "strata-shards-${size}" ([
    {
      name = modelFile;
      path = model;
    }
    {
      name = pleFile;
      path = ple;
    }
    {
      name = mtpFile;
      path = mtp;
    }
    {
      name = "tokenizer";
      path = "${tokenizer}/tokenizer";
    }
  ]);
  # The converted tokenizer: extract_hf writes <out>/tokenizer/ from the four published files.
  tokenizer =
    runCommand "strata-tokenizer-${size}"
      {
        nativeBuildInputs = [ toolsPython ];
        env.PYTHONDONTWRITEBYTECODE = "1";
        env.PYTHONPATH = "${strataTools}/terminal/tools";
      }
      ''
        ${toolsPython}/bin/python3 -c "import strata_tokenizer; strata_tokenizer.extract_hf('${tokenizerHf}/tokenizer', '$out', pre='qwen35')"
      '';
in
runCommand "strata-model-${size}"
  {
    meta = {
      description = "The Strata Qwen4-35B-A3B Ultra model: its pinned .strata file (~28.1 GB), the PLE Q4 table (~11.5 GB), the MTP draft layer and the converted tokenizer (~40.0 GB in all)";
      homepage = "https://huggingface.co/${repo}";
      # Qwen's base model terms, as setup.py records them for the model files
      license = lib.licenses.unfreeRedistributable;
      platforms = [ "x86_64-linux" ];
    };
    # the contract the Strata assembly reads: see the header
    passthru.strata = {
      inherit size;
      packName = size; # no pack: the name only keys the assembly's derivation
      modelName = size; # qwen4_family.model_key("Ultra")
      minEngine = "0.1.76"; # the first engine with the q4_lite kernels the .strata tiers need
      ram = "32";
      download = "40.0";
      memoryNote = "the best quality of the three builds, made for a 32 GB card or more; on a smaller card the experts that do not fit run from system RAM";
      family = "qwen4";
      shard1 = modelFile;
      ple = pleFile;
      mtpFile = mtpFile;
      inherit shards;
    };
  }
  ''
    mkdir -p $out
    ln -s ${shards} $out/shards
  ''
