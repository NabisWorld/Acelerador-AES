"""MiniSoC AES-128 - functional reference model validation."""

import random
from Crypto.Cipher import AES
from Crypto.Util.strxor import strxor
from golden_model import (
    golden_model, KEY_SIZE, BLOCK_SIZE, IV_SIZE, COUNTER_MASK,
    MODE_ECB, MODE_CBC, MODE_CTR, ENCRYPT, DECRYPT, SUPPORTED_MODES,
)

# Known answer vectors: FIPS 197 / NIST SP 800-38A
FIPS_KEY = bytes.fromhex("000102030405060708090A0B0C0D0E0F")
FIPS_PLAINTEXT = bytes.fromhex("00112233445566778899AABBCCDDEEFF")
FIPS_CIPHERTEXT = bytes.fromhex("69C4E0D86A7B0430D8CDB78070B4C55A")
NIST_KEY = bytes.fromhex("2B7E151628AED2A6ABF7158809CF4F3C")
NIST_PLAINTEXT = bytes.fromhex(
    "6BC1BEE22E409F96E93D7E117393172A"
    "AE2D8A571E03AC9C9EB76FAC45AF8E51"
    "30C81C46A35CE411E5FBC1191A0A52EF"
    "F69F2445DF4F9B17AD2B417BE66C3710"
)
NIST_ECB_CIPHERTEXT = bytes.fromhex(
    "3AD77BB40D7A3660A89ECAF32466EF97"
    "F5D3D58503B9699DE785895A96FDBAAF"
    "43B1CD7F598ECE23881B00E3ED030688"
    "7B0C785E27E8AD3F8223207104725DD4"
)
NIST_CBC_IV = bytes.fromhex("000102030405060708090A0B0C0D0E0F")
NIST_CBC_CIPHERTEXT = bytes.fromhex(
    "7649ABAC8119B246CEE98E9B12E9197D"
    "5086CB9B507219EE95DB113A917678B2"
    "73BED6B8E3C1743B7116E69E22229516"
    "3FF1CAA1681FAC09120ECA307586E1A7"
)
NIST_CTR_IV = bytes.fromhex("F0F1F2F3F4F5F6F70000000000000000")
NIST_CTR_COUNTER = 0xF8F9FAFBFCFDFEFF
NIST_CTR_CIPHERTEXT = bytes.fromhex(
    "874D6191B620E3261BEF6864990DB6CE"
    "9806F66B7970FDFF8617187BB9FFFDFF"
    "5AE4DF3EDBD5D35E5B4F09020DB03EAB"
    "1E031DDA2FBE03D1792170A0F3009CEE"
)

# Multiblock and round-trip test configurations
TEST_SEED = 2026
BLOCK_COUNTS = (1, 2, 256)
TEST_KEY = NIST_KEY
TEST_CBC_IV = NIST_CBC_IV
TEST_CTR_IV = NIST_CTR_IV
TEST_COUNTER = NIST_CTR_COUNTER
MODE_NAMES = {MODE_ECB: "ECB", MODE_CBC: "CBC", MODE_CTR: "CTR"}
ROUND_TRIP_CONFIGS = [
    {"name": "ZERO", "key": bytes(KEY_SIZE), "iv": bytes(IV_SIZE),
     "counter": 0},
    {"name": "NIST", "key": NIST_KEY, "iv": NIST_CBC_IV,
     "counter": 0x01234567FFFFFF80},
    {"name": "ALL_ONES", "key": bytes([0xFF] * KEY_SIZE),
     "iv": bytes([0xFF] * IV_SIZE), "counter": 0x123456789ABCDEF0},
]


def generate_test_data(num_blocks: int) -> bytes:
    rng = random.Random(TEST_SEED)
    return bytes(rng.getrandbits(8) for _ in range(num_blocks * BLOCK_SIZE))


# 7.1 - Input validation

def test_valid_inputs():
    total_tests = 0
    key = bytes(16)
    iv = bytes(16)
    for mode in SUPPORTED_MODES:
        for decrypt in (ENCRYPT, DECRYPT):
            for num_blocks in BLOCK_COUNTS:
                data = bytes(num_blocks * BLOCK_SIZE)
                result = golden_model(key=key, iv=iv, counter=0,
                                      mode=mode, decrypt=decrypt,
                                      num_blocks=num_blocks, data=data)
                assert isinstance(result, bytes)
                assert len(result) == len(data)
                total_tests += 1
    result = golden_model(key=key, iv=iv, counter=COUNTER_MASK,
                          mode=MODE_CTR, decrypt=ENCRYPT,
                          num_blocks=1, data=bytes(BLOCK_SIZE))
    assert isinstance(result, bytes)
    assert len(result) == BLOCK_SIZE
    total_tests += 1
    print(f"Valid input tests: {total_tests}")
    print("VALID INPUTS: PASS")
    return total_tests


def test_invalid_inputs():
    valid_config = {
        "key": bytes(KEY_SIZE), "iv": bytes(IV_SIZE), "counter": 0,
        "mode": MODE_ECB, "decrypt": ENCRYPT, "num_blocks": 1,
        "data": bytes(BLOCK_SIZE),
    }
    invalid_cases = [
        ("key", bytes(15), "Invalid AES-128 key"),
        ("key", bytes(17), "Invalid AES-128 key"),
        ("key", "invalid", "Invalid AES-128 key"),
        ("iv", bytes(15), "Invalid initialization vector"),
        ("iv", bytes(17), "Invalid initialization vector"),
        ("iv", "invalid", "Invalid initialization vector"),
        ("counter", -1, "Invalid 64-bit counter"),
        ("counter", 1 << 64, "Invalid 64-bit counter"),
        ("counter", 1.5, "Invalid 64-bit counter"),
        ("mode", 0b010, "Unsupported operation mode"),
        ("mode", 0b011, "Unsupported operation mode"),
        ("mode", 0b100, "Unsupported operation mode"),
        ("mode", 0b110, "Unsupported operation mode"),
        ("mode", 0b111, "Unsupported operation mode"),
        ("mode", 8, "Unsupported operation mode"),
        ("mode", -1, "Unsupported operation mode"),
        ("decrypt", -1, "Invalid operation direction"),
        ("decrypt", 2, "Invalid operation direction"),
        ("decrypt", "1", "Invalid operation direction"),
        ("num_blocks", -1, "Invalid number of blocks"),
        ("num_blocks", 0, "Invalid number of blocks"),
        ("num_blocks", 257, "Invalid number of blocks"),
        ("num_blocks", 0x00000201, "Invalid number of blocks"),
        ("num_blocks", 1.5, "Invalid number of blocks"),
        ("data", bytes(15), "Invalid input data size"),
        ("data", bytes(17), "Invalid input data size"),
        ("data", bytes(32), "Invalid input data size"),
        ("data", "invalid", "Input data must be bytes"),
    ]
    total_tests = 0
    for parameter, value, expected_error in invalid_cases:
        config = valid_config.copy()
        config[parameter] = value
        try:
            golden_model(**config)
        except ValueError as error:
            assert str(error) == expected_error, (
                f"Unexpected error for {parameter}: {error}"
            )
            print(f"[PASS] Invalid {parameter}: {value!r}")
            total_tests += 1
        else:
            raise AssertionError(f"Invalid {parameter} was accepted: {value!r}")
    print(f"Invalid input tests: {total_tests}")
    print("INVALID INPUTS: PASS")
    return total_tests


# 7.2 - Known answer tests

def run_known_answer_test(name, key, iv, counter, mode,
                          plaintext, expected_ciphertext):
    num_blocks = len(plaintext) // BLOCK_SIZE
    ciphertext = golden_model(key=key, iv=iv, counter=counter, mode=mode,
                              decrypt=ENCRYPT, num_blocks=num_blocks,
                              data=plaintext)
    assert ciphertext == expected_ciphertext, (
        f"{name} encryption failed\n"
        f"Expected: {expected_ciphertext.hex().upper()}\n"
        f"Obtained: {ciphertext.hex().upper()}"
    )
    print(f"[PASS] {name} Encrypt")
    recovered_plaintext = golden_model(key=key, iv=iv, counter=counter,
                                       mode=mode, decrypt=DECRYPT,
                                       num_blocks=num_blocks,
                                       data=expected_ciphertext)
    assert recovered_plaintext == plaintext, (
        f"{name} decryption failed\n"
        f"Expected: {plaintext.hex().upper()}\n"
        f"Obtained: {recovered_plaintext.hex().upper()}"
    )
    print(f"[PASS] {name} Decrypt")
    return 2


def test_known_answers():
    cases = [
        ("AES-128 FIPS", FIPS_KEY, bytes(IV_SIZE), 0, MODE_ECB,
         FIPS_PLAINTEXT, FIPS_CIPHERTEXT),
        ("NIST ECB", NIST_KEY, bytes(IV_SIZE), 0, MODE_ECB,
         NIST_PLAINTEXT, NIST_ECB_CIPHERTEXT),
        ("NIST CBC", NIST_KEY, NIST_CBC_IV, 0, MODE_CBC,
         NIST_PLAINTEXT, NIST_CBC_CIPHERTEXT),
        ("NIST CTR", NIST_KEY, NIST_CTR_IV, NIST_CTR_COUNTER, MODE_CTR,
         NIST_PLAINTEXT, NIST_CTR_CIPHERTEXT),
    ]
    total_tests = sum(run_known_answer_test(*case) for case in cases)
    print(f"Known answer tests: {total_tests}")
    print("KNOWN ANSWER TESTS: PASS")
    return total_tests


# 7.3 - Multiblock tests

def test_multiblock():
    total_tests = 0
    for mode in SUPPORTED_MODES:
        for num_blocks in BLOCK_COUNTS:
            plaintext = generate_test_data(num_blocks)
            iv = bytes(IV_SIZE)
            counter = 0
            if mode == MODE_ECB:
                cipher = AES.new(TEST_KEY, AES.MODE_ECB)
            elif mode == MODE_CBC:
                iv = TEST_CBC_IV
                cipher = AES.new(TEST_KEY, AES.MODE_CBC, iv=iv)
            elif mode == MODE_CTR:
                iv = TEST_CTR_IV
                counter = TEST_COUNTER
                cipher = AES.new(TEST_KEY, AES.MODE_CTR, nonce=iv[:8],
                                 initial_value=counter)
            else:
                raise AssertionError(f"Unexpected test mode: {mode}")
            expected_ciphertext = cipher.encrypt(plaintext)
            ciphertext = golden_model(key=TEST_KEY, iv=iv, counter=counter,
                                      mode=mode, decrypt=ENCRYPT,
                                      num_blocks=num_blocks, data=plaintext)
            assert len(ciphertext) == num_blocks * BLOCK_SIZE
            assert ciphertext == expected_ciphertext, (
                f"{MODE_NAMES[mode]} encryption failed for {num_blocks} blocks"
            )
            print(f"[PASS] {MODE_NAMES[mode]} Encrypt | Blocks: {num_blocks:3d}")
            total_tests += 1
            recovered_plaintext = golden_model(
                key=TEST_KEY, iv=iv, counter=counter, mode=mode,
                decrypt=DECRYPT, num_blocks=num_blocks, data=expected_ciphertext)
            assert len(recovered_plaintext) == num_blocks * BLOCK_SIZE
            assert recovered_plaintext == plaintext, (
                f"{MODE_NAMES[mode]} decryption failed for {num_blocks} blocks"
            )
            print(f"[PASS] {MODE_NAMES[mode]} Decrypt | Blocks: {num_blocks:3d}")
            total_tests += 1
    print(f"Multiblock tests: {total_tests}")
    print("MULTIBLOCK TESTS: PASS")
    return total_tests


# 7.4 - Round-trip tests

def test_round_trip():
    total_tests = 0
    for config in ROUND_TRIP_CONFIGS:
        for mode in SUPPORTED_MODES:
            for num_blocks in BLOCK_COUNTS:
                plaintext = generate_test_data(num_blocks)
                ciphertext = golden_model(
                    key=config["key"], iv=config["iv"], counter=config["counter"],
                    mode=mode, decrypt=ENCRYPT, num_blocks=num_blocks, data=plaintext)
                recovered_plaintext = golden_model(
                    key=config["key"], iv=config["iv"], counter=config["counter"],
                    mode=mode, decrypt=DECRYPT, num_blocks=num_blocks, data=ciphertext)
                assert len(ciphertext) == len(plaintext)
                assert len(recovered_plaintext) == len(plaintext)
                assert recovered_plaintext == plaintext, (
                    f"Round-trip failed: {config['name']} | "
                    f"{MODE_NAMES[mode]} | {num_blocks} blocks"
                )
                print(f"[PASS] {config['name']:8s} | {MODE_NAMES[mode]} | "
                      f"Blocks: {num_blocks:3d}")
                total_tests += 1
    print(f"Round-trip tests: {total_tests}")
    print("ROUND-TRIP TESTS: PASS")
    return total_tests


# 7.5 - MiniSoC-specific CTR counter formation and carry

def test_ctr_counter():
    key = NIST_KEY
    iv = NIST_CBC_IV
    initial_counter = 0x01234567FFFFFF80
    num_blocks = 256
    plaintext = generate_test_data(num_blocks)
    expected_checkpoints = {
        0: "0001020304050607092A4F6CF3F2F18F",
        1: "0001020304050607092A4F6CF3F2F18E",
        127: "0001020304050607092A4F6CF3F2F1F0",
        128: "0001020304050607092A4F630C0D0E0F",
        255: "0001020304050607092A4F630C0D0E70",
    }
    counter_blocks = []
    for block_index in range(num_blocks):
        current_counter = initial_counter + block_index
        counter_bytes = current_counter.to_bytes(8, byteorder="big")
        counter_blocks.append(iv[:8] + strxor(iv[8:], counter_bytes))
    checkpoints = 0
    for block_index, expected_hex in expected_checkpoints.items():
        assert counter_blocks[block_index] == bytes.fromhex(expected_hex), (
            f"Incorrect counter block at index {block_index}"
        )
        print(f"[PASS] Counter block {block_index:3d}: {expected_hex}")
        checkpoints += 1
    cipher = AES.new(key, AES.MODE_ECB)
    keystream = cipher.encrypt(b"".join(counter_blocks))
    expected_ciphertext = strxor(plaintext, keystream)
    ciphertext = golden_model(key=key, iv=iv, counter=initial_counter,
                              mode=MODE_CTR, decrypt=ENCRYPT,
                              num_blocks=num_blocks, data=plaintext)
    assert ciphertext == expected_ciphertext, "CTR counter encryption test failed"
    print("[PASS] CTR counter encryption")
    recovered_plaintext = golden_model(key=key, iv=iv, counter=initial_counter,
                                       mode=MODE_CTR, decrypt=DECRYPT,
                                       num_blocks=num_blocks, data=expected_ciphertext)
    assert recovered_plaintext == plaintext, "CTR counter decryption test failed"
    print("[PASS] CTR counter decryption")
    print(f"Counter checkpoints: {checkpoints}")
    print("CTR operation tests: 2")
    print("CTR COUNTER TESTS: PASS")
    return 2, checkpoints


def main():
    # Assertions are the test checks; never run this script with python -O.
    if not __debug__:
        raise RuntimeError("Run tests without Python optimization (-O)")
    total_tests = 0
    for test in (test_valid_inputs, test_invalid_inputs, test_known_answers,
                 test_multiblock, test_round_trip):
        print(f"\n=== {test.__name__} ===")
        total_tests += test()
    print("\n=== test_ctr_counter ===")
    ctr_tests, checkpoints = test_ctr_counter()
    total_tests += ctr_tests
    assert total_tests == 102
    assert checkpoints == 5
    print("\n=== GOLDEN MODEL VALIDATION SUMMARY ===")
    print(f"Test cases: {total_tests}")
    print(f"Counter checkpoints: {checkpoints}")
    print(f"Total checks: {total_tests + checkpoints}")
    print("GOLDEN MODEL VALIDATION: PASS")


if __name__ == "__main__":
    main()
