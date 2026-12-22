# WHOOP 5 / Maverick firmware image inspection

## Input and integrity

The user-provided archive was inspected locally without executing its contents.

- Uploaded archive: `MAVERICK-50.41.1.0.zbin(2).zip`
- Inner file: `maverick-50.41.1.0.zbin`
- Inner file size: **1,152,584 bytes**
- SHA-256 of the inner `.zbin`: **`1eddf82b2f97d28cad36baf494eae250130e2bd0fe54a538fca68593f8ff0c04`**
- The `.zbin` has a 512-byte outer header followed by a gzip stream at offset `0x200`.
- Decompressed image size: **1,734,960 bytes**.

The package header contains the version text `50.41.x.x` and build timestamp `2026-07-29T18:10:29`. The image contains the application label `Maverick main`.

**Version caveat:** the uploaded filename identifies the package as 50.41.1.0, but the embedded version field is masked as `50.41.x.x`. The file alone therefore does not independently prove the exact patch version. VITAL should compare the connected strap's Device Information firmware revision with the user's reported 50.41.1.0.

## Historical-transfer evidence found in the image

The image contains firmware event/signal names associated with the history path, including:

- `BLE_GOT_HIST_DATA_OR_META_START_CMPT_SIG`
- `BLE_GOT_HIST_RESP_ACK_CMPT_SIG`
- `BLE_GOT_HIST_META_END_CMPT_SIG`
- `BLE_GOT_HIST_RESULT_SIG`
- `BLE_ABORT_HISTORY_TRANSMIT_SIG`
- `BLE_HISTORY_BURST_SIZE_SIG`
- `FLASH_TRIM_RESPONSE_SIG`

It also contains log strings describing:

- sending metadata history end with `num_packets`, `flash_trim_page`, `flash_wrap_count`, and a two-part `now` value;
- awaiting a historical-data response from the phone;
- receiving a historical-result command and retrying it on timeout;
- a history-burst success message containing a two-part trim value;
- the start-response ACK, burst-result response ACK, and metadata-end completion paths.

Command-handler strings include `Command Send Historical Data`, `Command Historical Result`, `Command Abort Historical Transmits`, and enable/disable high-frequency historical sync.

## What this establishes

The target firmware image contains a multi-stage historical-transfer implementation, with metadata boundaries, data/event packet handling, a phone-response phase, retry handling, flash trim/wrap state, and an abort path. This supports continuing development of a receive-side state machine rather than treating historical delivery as an unstructured stream.

The END log is particularly useful: it shows that the firmware tracks packet count, flash trim page, flash wrap count, and a two-part time value when producing history-end metadata. It confirms that END metadata carries synchronization-relevant state; it does **not** reveal the wire offsets or widths of those fields.

## What this does not establish

String extraction is evidence of firmware features, not a decoded protocol specification. It does not by itself establish:

- the exact type-49 metadata byte offsets, field widths, or endianness;
- the exact byte range that the phone must echo in a response;
- the command ID/body and response timing for a successful history burst;
- whether a given response causes flash trimming, or the exact conditions under which it does;
- compatibility of every type-47 record layout with this exact patch release.

In particular, the presence of the words `trim`, `wrap_count`, or `ACK` is not sufficient reason to construct a cursor or send an acknowledgement.

## VITAL implementation gate

VITAL 0.15.0 keeps historical metadata receive-only:

1. Validate the WHOOP frame envelope and CRC before classifying metadata.
2. Stage type-47 records only between a validated START and END.
3. Persist a completed chunk only at END, retaining the complete END frame and its opaque payload.
4. Discard unterminated or over-capacity chunks.
5. Do not send a history request, result/ACK command, trim command, or advance a cursor.

The current END payload length check is only a conservative classification gate; it is not a field decoder.

Before enabling any write or cursor advancement, the next evidence must be a byte-for-byte, sanitized capture from the physical strap, correlated with its Device Information firmware revision. The capture must include START, at least one END, the phone-side response exchange, and COMPLETE. The END token must be preserved exactly and only acknowledged after VITAL has durably committed the corresponding records and cursor in one transaction.
