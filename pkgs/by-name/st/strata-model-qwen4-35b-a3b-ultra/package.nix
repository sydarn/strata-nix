# Strata's own Qwen4-35B-A3B "Ultra" build: the .strata file, the PLE n-gram table and the MTP draft
# sidecar, pinned from the strata-engine/Qwen4-35B-A3B-Strata repository at the revision setup.py's pins
# (strata_control/qwen4_family.py FILES / TOKENIZER_FILES) name. v0.2.34 dropped strata-q4-lite, so the
# package converts the files for the main `strata` engine at build time, the steps of setup.py's
# qwen4_main_prepare, with the tools of the strata-tools pin:
#   qwen4_strata_to_gguf.py (Q4S_ROT=0)   the dense half as a qwen4exp GGUF; the routed experts stay in the
#                                         .strata, whose path the GGUF carries in qwen4exp.strata_experts
#   iq_pack.py --compat-bf16              the engine pack; its tokenizer/ is cut from the converted GGUF
#   qwen4_strata_pack_fix.py --q4s        the pack's native_experts.txt in the v6 Q4S layout
#   terminal/data/qwen4_strp_ranks.bin    the calibrated expert profile (STRP v1)
#   qwen4_mtp_strata_rt.py                the draft layer (dense.bin, dense.txt, experts.txt)
#
# One by-name package per build, so a build is a package: services.strata.model takes one, and switching
# build costs the engines and the server nothing.
#
# The output is two links, so the payload and the conversion stay in their own store paths and the assembly
# can point at each:
#   shards/   the pinned files under their local names
#   main/     the conversion, in the layout qwen4_family.main_paths names:
#             <build>/Ultra.gguf, <build>/pack/, <build>/profile.bin, <build>/mtp/rt/
#
# What the assembly needs is in passthru.strata: the size, the local file names, the model_name the API
# reports, the conversion's <build> element and GGUF name, and the first engine version that can run it.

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
  build = "ultra"; # the main/<build>/ element, as main_paths lowercases the build's name
  ggufName = "Ultra.gguf"; # the converted dense GGUF: <Tier>.gguf is what build_of_converted_file reads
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

  # The four published tokenizer files (qwen4_family.TOKENIZER_FILES' pins), under their published names.
  # The converter reads them from the HF_DIR_LAYOUT below; the pack's tokenizer/ is cut from the converted
  # GGUF by iq_pack.py (strata_tokenizer.py), as on the main route.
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
  # build_hf_dir's layout, what qwen4_strata_to_gguf.py's --hf-dir expects: the three tokenizer files under
  # tokenizer-compat/, generation_config.json at the root.
  tokenizerHf = linkFarm "strata-qwen4-hf-${size}" (
    lib.mapAttrsToList (name: path: {
      name = if name == "generation_config.json" then name else "tokenizer-compat/${name}";
      inherit path;
    }) tokenizerRawFiles
  );

  # Python for the conversion: numpy (the reader and the writer), zstandard (the .strata's compressed
  # sections), pyyaml (the vendored gguf's metadata module) and regex (strata_tokenizer.py, which
  # iq_pack.py runs as a subprocess).
  convertPython = python3.withPackages (p: [
    p.numpy
    p.zstandard
    p.pyyaml
    p.regex
  ]);
  tools = "${strataTools}/terminal/tools";

  # The conversion, in the layout qwen4_family.main_paths names under main/<build>/. Q4S_ROT=0 writes the
  # un-rotated dense tensors, what setup.py's qwen4_main_prepare runs (Q4S_ROT=1 is the Metal variant).
  conversion =
    runCommand "strata-qwen4-convert-${size}"
      {
        nativeBuildInputs = [ convertPython ];
        env.PYTHONDONTWRITEBYTECODE = "1";
        env.PYTHONPATH = "${tools}";
      }
      ''
        mkdir -p $out/${build}
        cd $out/${build}
        export Q4S_ROT=0
        # the dense half as a qwen4exp GGUF: the experts stay in the .strata, whose path the GGUF carries
        # in qwen4exp.strata_experts; the header carries the tokenizer and the PLE hash tables
        ${convertPython}/bin/python3 ${tools}/qwen4_strata_to_gguf.py \
          --strata ${model} --hf-dir ${tokenizerHf} --ple-gguf ${ple} --out ${ggufName}
        # the engine pack (its tokenizer/ comes from the converted GGUF), then the v6 Q4S expert table
        ${convertPython}/bin/python3 ${tools}/iq_pack.py --gguf ${ggufName} --out pack --compat-bf16
        ${convertPython}/bin/python3 ${tools}/qwen4_strata_pack_fix.py pack --q4s --strata ${model}
        # the calibrated expert profile: the ranks file is the STRP v1 profile write_main_profile copies
        cp ${strataTools}/terminal/data/qwen4_strp_ranks.bin profile.bin
        # the draft layer: dense.bin, dense.txt and experts.txt, whose strata_file names the sidecar
        ${convertPython}/bin/python3 ${tools}/qwen4_mtp_strata_rt.py --strata ${mtp} --out mtp/rt
      '';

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
  ]);
in
runCommand "strata-model-${size}"
  {
    meta = {
      description = "The Strata Qwen4-35B-A3B Ultra model: its pinned .strata file (~28.1 GB), the PLE Q4 table (~11.5 GB) and the MTP draft sidecar, converted for the main strata engine (~40.0 GB in all)";
      homepage = "https://huggingface.co/${repo}";
      # Qwen's base model terms, as setup.py records them for the model files
      license = lib.licenses.unfreeRedistributable;
      platforms = [ "x86_64-linux" ];
    };
    # the contract the Strata assembly reads: see the header
    passthru.strata = {
      inherit size;
      packName = size; # the name keys the assembly's pack link
      modelName = size; # qwen4_family.model_key("Ultra")
      minEngine = "0.1.84"; # the first engine with the Linux HIP grow order (--kv-grow) the main route names
      ram = "32";
      download = "40.0";
      memoryNote = "the best quality of the three builds, made for a 32 GB card or more; on a smaller card the experts that do not fit run from system RAM";
      family = "qwen4";
      shard1 = modelFile;
      ple = pleFile;
      mtpFile = mtpFile;
      inherit shards;
      inherit build ggufName; # the conversion's place under main/ and the GGUF's name in it
    };
  }
  ''
    mkdir -p $out
    ln -s ${shards} $out/shards
    ln -s ${conversion} $out/main
  ''
