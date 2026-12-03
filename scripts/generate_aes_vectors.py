"""Generate MiniSoC AES-128 test vectors for the SystemVerilog testbench.

Run from the repository with:
    python3 scripts/generate_aes_vectors.py
Or choose an output directory with --output-dir.
Existing unrelated files in the output directory are preserved.
"""

import argparse
import random
from pathlib import Path

from golden_model import (
    golden_model, BLOCK_SIZE, MAX_BLOCKS, COUNTER_MASK,
    MODE_ECB, MODE_CBC, MODE_CTR, ENCRYPT, DECRYPT,
)

KEY = bytes.fromhex("2B7E151628AED2A6ABF7158809CF4F3C")
IV = bytes.fromhex("000102030405060708090A0B0C0D0E0F")
COUNTER = 0x01234567FFFFFF80
SEED = 2026
MODES = {"ECB": MODE_ECB, "CBC": MODE_CBC, "CTR": MODE_CTR}
BLOCK_COUNTS = (1, 2, 256)
WORD_SIZE = 4
MEMORY_WORDS = 1024
WORDS_PER_BLOCK = BLOCK_SIZE // WORD_SIZE
OUTPUT_DIR = Path(__file__).resolve().parents[1] / "tb" / "vectors"


def build_plaintext():
    blocks = [bytes.fromhex(value) for value in (
        "6BC1BEE22E409F96E93D7E117393172A",
        "AE2D8A571E03AC9C9EB76FAC45AF8E51",
        "30C81C46A35CE411E5FBC1191A0A52EF",
        "F69F2445DF4F9B17AD2B417BE66C3710",
    )]
    rng = random.Random(SEED)
    while len(blocks) < MAX_BLOCKS:
        blocks.append(rng.getrandbits(128).to_bytes(BLOCK_SIZE, "big"))
    assert len(set(blocks)) == MAX_BLOCKS
    assert MAX_BLOCKS * BLOCK_SIZE == MEMORY_WORDS * WORD_SIZE
    return b"".join(blocks)


def create_test_case(test_id, mode_name, mode, decrypt, num_blocks,
                     input_data, expected_data):
    direction = "decrypt" if decrypt == DECRYPT else "encrypt"
    return {
        "id": test_id,
        "name": f"{mode_name.lower()}_{direction}_{num_blocks:03d}",
        "key": KEY, "iv": IV, "counter": COUNTER,
        "mode": mode, "decrypt": decrypt, "num_blocks": num_blocks,
        "input_data": input_data, "expected_data": expected_data,
        "expected_busy": 0, "expected_done": 1, "expected_error": 0,
        "expected_blocks_done": num_blocks,
    }


def generate_test_cases():
    cases = []
    all_plaintext = build_plaintext()
    for mode_name, mode in MODES.items():
        for num_blocks in BLOCK_COUNTS:
            plaintext = all_plaintext[:num_blocks * BLOCK_SIZE]
            ciphertext = golden_model(
                key=KEY, iv=IV, counter=COUNTER, mode=mode,
                decrypt=ENCRYPT, num_blocks=num_blocks, data=plaintext,
            )
            recovered = golden_model(
                key=KEY, iv=IV, counter=COUNTER, mode=mode,
                decrypt=DECRYPT, num_blocks=num_blocks, data=ciphertext,
            )
            assert recovered == plaintext, f"Round-trip failed: {mode_name}, {num_blocks}"
            cases.append(create_test_case(
                len(cases) + 1, mode_name, mode, ENCRYPT, num_blocks,
                plaintext, ciphertext,
            ))
            cases.append(create_test_case(
                len(cases) + 1, mode_name, mode, DECRYPT, num_blocks,
                ciphertext, plaintext,
            ))
    return cases


def validate_test_cases(cases):
    assert len(cases) == 18
    assert [c["id"] for c in cases] == list(range(1, 19))
    assert len({c["name"] for c in cases}) == 18
    combinations = {(mode, direction, count) for mode in MODES.values()
                    for direction in (ENCRYPT, DECRYPT) for count in BLOCK_COUNTS}
    assert {(c["mode"], c["decrypt"], c["num_blocks"]) for c in cases} == combinations
    for c in cases:
        assert len(c["key"]) == len(c["iv"]) == BLOCK_SIZE
        assert 0 <= c["counter"] <= COUNTER_MASK
        assert len(c["input_data"]) == len(c["expected_data"]) == c["num_blocks"] * BLOCK_SIZE
        assert c["num_blocks"] * WORDS_PER_BLOCK <= MEMORY_WORDS
        assert (c["expected_busy"], c["expected_done"], c["expected_error"]) == (0, 1, 0)
        assert c["expected_blocks_done"] == c["num_blocks"]


def bytes_to_words(data):
    if len(data) % WORD_SIZE:
        raise ValueError("Invalid data length")
    return [int.from_bytes(data[i:i + WORD_SIZE], "big")
            for i in range(0, len(data), WORD_SIZE)]


def words_to_bytes(words):
    return b"".join(word.to_bytes(WORD_SIZE, "big") for word in words)


def test_word_conversion():
    block = bytes.fromhex("00112233445566778899AABBCCDDEEFF")
    words = bytes_to_words(block)
    assert words == [0x00112233, 0x44556677, 0x8899AABB, 0xCCDDEEFF]
    assert words_to_bytes(words) == block
    print("WORD CONVERSION: PASS")


def build_config_words(case):
    # Verification file layout; not the SPI register map.
    words = bytes_to_words(case["key"]) + bytes_to_words(case["iv"])
    words += [(case["counter"] >> 32) & 0xFFFFFFFF, case["counter"] & 0xFFFFFFFF]
    words += [case["mode"], case["decrypt"], case["num_blocks"]]
    words += [case["expected_busy"], case["expected_done"], case["expected_error"],
              case["expected_blocks_done"], case["id"]]
    assert len(words) == 18
    return words


def write_hex_file(path, words):
    with path.open("w", encoding="ascii", newline="\n") as file:
        for word in words:
            if not 0 <= word <= 0xFFFFFFFF:
                raise ValueError("Invalid 32-bit word")
            file.write(f"{word:08X}\n")


def read_hex_file(path):
    lines = path.read_text(encoding="ascii").splitlines()
    assert all(len(line) == 8 and all(ch in "0123456789ABCDEF" for ch in line)
               for line in lines), f"Invalid HEX format: {path}"
    return [int(line, 16) for line in lines]


def export_test_case(case, output_dir):
    folder_name = f"{case['id']:02d}_{case['name']}"
    case_dir = output_dir / folder_name
    case_dir.mkdir(parents=True, exist_ok=True)
    config_words = build_config_words(case)
    input_words = bytes_to_words(case["input_data"])
    expected_words = bytes_to_words(case["expected_data"])
    count = case["num_blocks"] * WORDS_PER_BLOCK
    assert len(input_words) == len(expected_words) == count
    write_hex_file(case_dir / "config.hex", config_words)
    write_hex_file(case_dir / "input.hex", input_words)
    write_hex_file(case_dir / "expected.hex", expected_words)
    # Read-back validation of the files just written.
    assert read_hex_file(case_dir / "config.hex") == config_words
    assert words_to_bytes(read_hex_file(case_dir / "input.hex")) == case["input_data"]
    assert words_to_bytes(read_hex_file(case_dir / "expected.hex")) == case["expected_data"]
    return folder_name


def export_all_test_cases(cases, output_dir):
    output_dir.mkdir(parents=True, exist_ok=True)
    manifest = []
    print("\n=== GOLDEN MODEL - VECTOR EXPORT ===\n")
    for case in cases:
        folder = export_test_case(case, output_dir)
        manifest.append(folder)
        print(f"[PASS] {folder} | {case['num_blocks'] * WORDS_PER_BLOCK} words")
    manifest_path = output_dir / "manifest.txt"
    manifest_path.write_text("\n".join(manifest) + "\n", encoding="ascii")
    assert manifest_path.read_text(encoding="ascii").splitlines() == manifest
    # Count only the generated files, not older S-box or other vectors.
    generated_hex = [output_dir / name / file_name for name in manifest
                     for file_name in ("config.hex", "input.hex", "expected.hex")]
    assert len(generated_hex) == 54 and all(path.is_file() for path in generated_hex)
    total_blocks = sum(case["num_blocks"] for case in cases)
    total_words = total_blocks * WORDS_PER_BLOCK
    print(f"\nTotal test cases: {len(manifest)}")
    print(f"Total blocks: {total_blocks}")
    print(f"Input words: {total_words}")
    print(f"Expected words: {total_words}")
    print(f"HEX files generated: {len(generated_hex)}")
    print(f"Total files generated: {len(generated_hex) + 1}")
    print(f"Output directory: {output_dir.resolve()}")
    print("VECTOR EXPORT: PASS")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=OUTPUT_DIR,
                        help="Destination for generated vectors (default: tb/vectors)")
    args = parser.parse_args()
    test_word_conversion()
    cases = generate_test_cases()
    validate_test_cases(cases)
    print("TEST CASE GENERATION: PASS")
    export_all_test_cases(cases, args.output_dir)


if __name__ == "__main__":
    main()
