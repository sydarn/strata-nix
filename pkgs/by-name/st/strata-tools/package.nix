# The Strata tools the model layer runs at build time, pinned to their own revision.
#
# This pin is why the model packages survive a Strata release. Nix is input-addressed: a derivation that
# reads the engine's own source tree re-runs whenever the engine tag moves, even when the file it runs is
# byte-identical. So the pack and the MTP extract run this store path instead, and it moves only when one of
# the files listed below changes - which is the expensive thing to disturb (the pack reads ~68 GB of GGUF).
#
# Since 0.2.16 the source tree is engine/ + terminal/, so the tree below mirrors it: the tools live in
# terminal/tools/, and tools/_paths.py finds the vendored gguf-py at engine/third_party/strata-gguf-py
# (the layout it probes: <tree>/terminal/../engine/third_party/...). mtp_fetch.py imports
# strata_control.netpolicy and strata_control.tls, so those two ride along; the build never calls them.
# iq_pack.py runs strata_tokenizer.py as a subprocess and imports exit_with_parent, and the MTP output
# carries terminal/data/draft_vocab.bin, which the engine reads with the draft layer. The Qwen4 model
# packages run the main-route conversion from here too (v0.2.34 dropped strata-q4-lite): the qwen4_*
# tools below plus terminal/data/qwen4_strp_ranks.bin, the calibrated expert profile.

{
  lib,
  runCommand,
  fetchFromGitHub,
}:
let
  # The tag these tools are taken from. Move it only when a file below changes in a way that changes
  # output: v0.2.34 changed only qwen4_gguf_meta.py's error path, so the tag stays at v0.2.33 - moving it
  # re-runs every pack over ~68 GB and the ~55 GB extract for output that is byte-identical.
  version = "0.2.33";
  src = fetchFromGitHub {
    owner = "Niko1221";
    repo = "Strata";
    rev = "v${version}";
    hash = "sha256-FDaoW9R0OmXOpItJUHw4pEuYBhMrSedDLF4ggmIyowU=";
  };

  # The transitive closure of what the build runs: iq_pack.py (which runs strata_tokenizer.py as a
  # subprocess and imports _paths/gguf_reader/exit_with_parent), Strata's own GGUF library the packs and the
  # MTP scripts use (strata_gguf.py + its core/quant modules), the three MTP scripts - mtp_fetch.py for the
  # SHA256 table its extractor checks against (#327) - and the Qwen4 main-route conversion chain
  # (qwen4_strata_to_gguf.py over qwen4_strata_reader/qwen4_gguf_meta and the vendored gguf,
  # qwen4_strata_pack_fix.py, qwen4_mtp_strata_rt.py). Add a file here when a tool starts importing another
  # one; the build fails with an ImportError until it is listed.
  toolsFiles = [
    "_paths.py"
    "exit_with_parent.py"
    "gguf_reader.py"
    "iq_pack.py"
    "mtp_fetch.py"
    "mtp_pack.py"
    "mtp_rt.py"
    "qwen4_gguf_meta.py"
    "qwen4_mtp_strata_rt.py"
    "qwen4_strata_pack_fix.py"
    "qwen4_strata_reader.py"
    "qwen4_strata_to_gguf.py"
    "strata_gguf.py"
    "strata_gguf_core.py"
    "strata_quants.py"
    "strata_quant_tables.py"
    "strata_tokenizer.py"
  ];
  controlFiles = [
    "__init__.py"
    "netpolicy.py"
    "tls.py"
  ];
in
runCommand "strata-tools-${version}"
  {
    meta = {
      description = "The Strata packing tools at ${version}, pruned to the files the model layer runs";
      homepage = "https://github.com/Niko1221/Strata";
      license = lib.licenses.mit;
      platforms = [ "x86_64-linux" ];
    };
    # the tag these tools came from, for a consumer that wants to say which release made a pack
    passthru.toolsVersion = version;
  }
  ''
    mkdir -p $out/terminal/tools $out/terminal/strata_control $out/terminal/data $out/engine/third_party
    ${lib.concatMapStringsSep "\n" (
      f: "cp ${src}/terminal/tools/${f} $out/terminal/tools/${f}"
    ) toolsFiles}
    ${lib.concatMapStringsSep "\n" (
      f: "cp ${src}/terminal/strata_control/${f} $out/terminal/strata_control/${f}"
    ) controlFiles}
    cp ${src}/terminal/data/draft_vocab.bin $out/terminal/data/draft_vocab.bin
    cp ${src}/terminal/data/qwen4_strp_ranks.bin $out/terminal/data/qwen4_strp_ranks.bin
    # the vendored gguf-py tools/_paths.py probes for at <tree>/engine/third_party/strata-gguf-py
    cp -r ${src}/engine/third_party/strata-gguf-py $out/engine/third_party/strata-gguf-py
  ''
