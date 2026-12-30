# WHOOP 5 / Maverick firmware image inspection

## Input and integrity

The uploaded archive was inspected locally without executing its contents.

- Uploaded archive: `MAVERICK-50.41.1.0.zbin(2).zip`
- Inner file: `maverick-50.41.1.0.zbin`
- Inner file size: **1,152,584 bytes**
- SHA-256 of the inner `.zbin`: **`1eddf82b2f97d28cad36baf494eae250130e2bd0fe54a538fca68593f8ff0c04`**
- The `.zbin` has a 512-byte outer header followed by a gzip stream at offset `0x200`.
- Decompressed image size: **1,734,960 bytes**
- SHA-256 of the decompressed image: **`74b52a33fa138c1b17a426137f1f21648a83d8d35ddfb00398872327ad8d1e80`**

The package header contains the masked version text `50.41.x.x`, build timestamp `2026-07-29T18:10:29`, and build identifier prefix `ed1b41e2cd566dedfd5d7f0a`. The image contains the application label `Maverick main`.

### Version identification update

The decompressed image contains a separate literal string **`50.41.1.0` at file offset `0x0C4FAE`**. A second literal `50.41.x.x` appears at `0x0C4FD8`. This is stronger evidence than the masked outer-header field and is consistent with the ZIP filename identifying the package as **50.41.1.0**. It still does not prove which firmware is installed on a particular strap; VITAL must compare the connected device's standard Device Information firmware revision with this image when the WHOOP is available.

## Historical-transfer evidence found in the image

The following NUL-terminated strings were located in the decompressed image. Offsets below are offsets into that decompressed image, not BLE packet offsets.

| Image offset | Extracted string / evidence |
|---|---|
| `0x0B2C9E` | `BLE_GOT_HIST_DATA_OR_META_START_CMPT_SIG` |
| `0x0B2CC7` | `BLE_GOT_HIST_RESP_ACK_CMPT_SIG` |
| `0x0B2CE6` | `BLE_GOT_HIST_META_END_CMPT_SIG` |
| `0x0B2DBF` | `BLE_GOT_HIST_RESULT_SIG` |
| `0x0B2BF3` | `BLE_ABORT_HISTORY_TRANSMIT_SIG` |
| `0x0B2938` | `FLASH_TRIM_RESPONSE_SIG` |
| `0x0BCEEE` | `Sending Metadata History End; num_packets:%u, flash_trim_page:%u, flash_wrap_count:%u, now:%u,%u` |
| `0x0BCF5C` | `Awaiting Historical Data Response (from phone)` |
| `0x0BCFD6` | `Historical Result Command Timeout Count:%u!` |
| `0x0BD00F` | `Out of Historical Result Command Retries!` |
| `0x0BD074` | `Got Historical Result Command` |
| `0x0BD09F` | `History burst success. Trim: 0x%08x:%08x (%u:%u)` |
| `0x0BD630` | History START resets data/event packet counters |
| `0x0BD677` | A history packet received outside START/END is logged |
| `0x0BD800` | History metadata burst END send-complete signal path |
| `0x0BD83C` | History burst-result response ACK path |
| `0x0BD8B5` | History START response ACK path that starts a burst |
| `0x0BF1FA` | `Command Send Historical Data` |
| `0x0BF223` | `Command Historical Result` |
| `0x0C16FF` | `BLE Command Response Historical Result` |
| `0x0BF249` | `Force Trim Level; trim page:%u wrap count:%u` |
| `0x0BF2D5` | `Command Force Read Pointer; read page:%u wrap count:%u` |

The image also contains flash logs for trim requests and special trim-all / pointer-reset modes. These are storage-management paths, not ordinary history parsing, and are not used by VITAL.

## What this establishes

The binary supports the existence of a multi-stage historical-transfer implementation: history START, packet/event accumulation, metadata END, a phone response phase, a separate historical-result command/response path, retry handling, burst completion, and flash trim/wrap bookkeeping.

The END log confirms that the firmware tracks at least the following values while producing metadata: packet count, flash trim page, flash wrap count, and a two-part `now` value. The successful-burst log prints a two-word trim value. These logs are valuable for identifying the fields and state transitions to investigate in disassembly, but they do **not** establish the byte offsets, widths, endianness, or which exact bytes are echoed by the phone.

The two ACK-related signal names and the three log paths are not interchangeable. In particular, the firmware distinguishes the response to START, metadata END send completion, and the historical-result response ACK. VITAL must not collapse these into one generic ACK.

## What this does not establish

String extraction and static inspection do not by themselves establish:

- the exact type-49 metadata byte offsets, field widths, or endianness;
- whether the phone-side response is a dedicated command, an ACK payload, or a staged exchange for this precise firmware path;
- the exact command ID/revision/body required for the history request or historical result;
- the raw response bytes and retry/timeout semantics;
- whether a given response causes flash trimming, or the exact conditions under which it does;
- compatibility of every packet-47 R18/R20/R21/R26 layout with this exact image and strap hardware.

The presence of the words `trim`, `wrap_count`, or `ACK` is not sufficient reason to construct a cursor or send an acknowledgement. The `Force Trim Level` and `Force Read Pointer` paths are explicitly excluded from VITAL's design.

## VITAL implementation gate

VITAL 0.15.x keeps historical metadata receive-only:

1. Validate the WHOOP frame envelope and CRC before classifying metadata.
2. Stage type-47 records only between a validated START and END.
3. Persist a completed chunk only at END, retaining the complete END frame and opaque payload.
4. Commit the END frame and all records in the chunk in the same SQLite transaction.
5. Discard unterminated or over-capacity chunks.
6. Do not send a history request, result/ACK command, trim command, or advance a cursor.

Before enabling any write or cursor advancement, VITAL still requires byte-for-byte, sanitized captures from the physical strap, correlated with its Device Information firmware revision. The capture must establish START, at least one END, all phone-side response stages, and COMPLETE. The END token must be preserved exactly and only acknowledged after VITAL has durably committed the corresponding records and cursor in one transaction.


## Firmware container and instruction-set observations

The decompressed file contains a second 512-byte firmware-image header. Its length field at offset `0x04` is `0x001A7730`, matching the number of bytes after that header. The executable payload therefore begins at decompressed-file offset `0x200`.

At that payload start (decompressed-file offset `0x200`), the first words are consistent with a little-endian Cortex-M vector table:

- Initial stack pointer: `0x10009C40`.
- Reset-vector value: `0x0004A4D9` (Thumb bit set; handler address `0x0004A4D8`).
- Additional vector entries point to Thumb addresses such as `0x000EB56C`, `0x000EB4EC`, and `0x000EB50C`.

The handler address maps to decompressed-file offset `0x4A6D8` after accounting for the 512-byte image header. LLVM's ARM Thumb disassembler recognizes coherent Thumb/Thumb-2 instruction sequences at that location and in nearby code. This is evidence for an ARM Cortex-M-style image layout; it does not identify the exact MCU model or memory/peripheral map.

The version literal `50.41.1.0` is at decompressed-file offset `0x0C4FAE`, corresponding to payload-relative offset `0x0C4DAE`. Historical string offsets in the earlier section are decompressed-file offsets (including the 512-byte image header), not offsets into BLE frames.

### Additional historical state-machine log evidence

The image also contains strings describing a transition from “Historical Bursting” to “Historical Await”, and separate timeout/retry paths for metadata START, metadata END, data packets, event packets and unexpected packets. It logs when a START resets data/event packet counters; it has a specific warning for history packets received outside a START/END interval; and it logs when newer data/event-storage version information is received before returning to Historical Await. These are consistent with a stateful, packet-type-aware transfer rather than a single unstructured stream.

The current image is a raw firmware payload, not a symbolized ELF or source package. I have not established reliable cross-references from these logging strings to their exact handler routines, and therefore have not inferred command IDs, response bodies, retry counts or cursor arithmetic from the strings alone.

## Device-side decode gate

VITAL 0.15.2 has two explicit policies. `referenceBaseline` supports offline tests of the public reference layouts. `opaqueOnly` validates the frame envelope/CRC but keeps type-47 and type-49 semantics opaque. CoreBluetooth uses `opaqueOnly` until a sanitized capture from the physical strap, correlated with its Device Information firmware revision, validates the exact target behavior.
