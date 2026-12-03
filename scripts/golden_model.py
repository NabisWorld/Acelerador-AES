"""
MiniSoC AES-128 - Golden Model

Functional reference model for AES Engine verification.

Supported modes:
    ECB, CBC and CTR.

Supported operations:
    Encryption and decryption of 1 to 256 AES blocks.
"""

from Crypto.Cipher import AES


# ==========================================================
# AES PARAMETERS
# ==========================================================

KEY_SIZE = 16
BLOCK_SIZE = 16
IV_SIZE = 16

COUNTER_BITS = 64
COUNTER_MASK = (1 << COUNTER_BITS) - 1

MAX_BLOCKS = 256


# ==========================================================
# OPERATION MODES AND DIRECTIONS
# ==========================================================

MODE_ECB = 0b000
MODE_CBC = 0b001
MODE_CTR = 0b101

ENCRYPT = 0
DECRYPT = 1

SUPPORTED_MODES = (
    MODE_ECB,
    MODE_CBC,
    MODE_CTR
)


# ==========================================================
# INPUT VALIDATION
# ==========================================================

def validate_inputs(
    key: bytes,
    iv: bytes,
    counter: int,
    mode: int,
    decrypt: int,
    num_blocks: int,
    data: bytes
) -> None:

    if not isinstance(key, bytes) or len(key) != KEY_SIZE:
        raise ValueError("Invalid AES-128 key")

    if not isinstance(iv, bytes) or len(iv) != IV_SIZE:
        raise ValueError("Invalid initialization vector")

    if type(counter) is not int or not 0 <= counter <= COUNTER_MASK:
        raise ValueError("Invalid 64-bit counter")

    if type(mode) is not int or mode not in SUPPORTED_MODES:
        raise ValueError("Unsupported operation mode")

    if type(decrypt) is not int or decrypt not in (ENCRYPT, DECRYPT):
        raise ValueError("Invalid operation direction")

    if type(num_blocks) is not int or not 1 <= num_blocks <= MAX_BLOCKS:
        raise ValueError("Invalid number of blocks")

    if not isinstance(data, bytes):
        raise ValueError("Input data must be bytes")

    if len(data) != num_blocks * BLOCK_SIZE:
        raise ValueError("Invalid input data size")


# ==========================================================
# ECB REFERENCE MODEL
# ==========================================================

def aes_ecb(
    key: bytes,
    data: bytes,
    decrypt: int
) -> bytes:

    cipher = AES.new(key, AES.MODE_ECB)

    if decrypt == DECRYPT:
        return cipher.decrypt(data)

    return cipher.encrypt(data)


# ==========================================================
# CBC REFERENCE MODEL
# ==========================================================

def aes_cbc(
    key: bytes,
    iv: bytes,
    data: bytes,
    decrypt: int
) -> bytes:

    cipher = AES.new(key, AES.MODE_CBC, iv=iv)

    if decrypt == DECRYPT:
        return cipher.decrypt(data)

    return cipher.encrypt(data)


# ==========================================================
# CTR REFERENCE MODEL
# ==========================================================

def aes_ctr(
    key: bytes,
    iv: bytes,
    counter: int,
    data: bytes
) -> bytes:

    cipher = AES.new(key, AES.MODE_ECB)

    iv_int = int.from_bytes(iv, byteorder="big")

    result = bytearray()

    for offset in range(0, len(data), BLOCK_SIZE):

        # Get the current input block
        block = data[offset:offset + BLOCK_SIZE]

        # Generate the counter block
        counter_block = (
            iv_int ^ counter
        ).to_bytes(BLOCK_SIZE, byteorder="big")

        # Generate the keystream
        keystream = cipher.encrypt(counter_block)

        # XOR the input block with the keystream
        output_block = bytes(
            a ^ b for a, b in zip(block, keystream)
        )

        # Store the processed block
        result.extend(output_block)

        # Increment the 64-bit counter
        counter = (counter + 1) & COUNTER_MASK

    return bytes(result)


# ==========================================================
# GOLDEN MODEL MAIN INTERFACE
# ==========================================================

def golden_model(
    key: bytes,
    iv: bytes,
    counter: int,
    mode: int,
    decrypt: int,
    num_blocks: int,
    data: bytes
) -> bytes:

    validate_inputs(
        key,
        iv,
        counter,
        mode,
        decrypt,
        num_blocks,
        data
    )

    if mode == MODE_ECB:
        return aes_ecb(key, data, decrypt)

    elif mode == MODE_CBC:
        return aes_cbc(key, iv, data, decrypt)

    elif mode == MODE_CTR:
        return aes_ctr(key, iv, counter, data)

    else:
        raise ValueError("Unsupported operation mode")