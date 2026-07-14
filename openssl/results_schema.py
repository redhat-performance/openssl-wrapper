import pydantic
import datetime

from enum import Enum

class Benchmark(Enum):
	aes_128_gcm = "aes_128_gcm"
	aes_256_gcm = "aes_256_gcm"
	chacha20 = "chacha20"
	chacha20_poly1305 = "chacha20_poly1305"
	rsa4096_decr = "rsa4096_decr"
	rsa4096_encr = "rsa4096_encr"
	rsa4096_sign = "rsa4096_sign"
	rsa4096_verify = "rsa4096_verify"
	sha256 = "sha256"
	sha512 = "sha512"

class openssl_Results (pydantic.BaseModel):
    Test: Benchmark
    threads: int = pydantic.Field(gt=0)
    ops_per_sec: int = pydantic.Field(gt=0)
    Start_Date: datetime.datetime
    End_Date: datetime.datetime
