# frozen_string_literal: true
# strict: true

module SpinZip
  module Format
    LOCAL_HEADER_SIG = 0x04034b50
    CENTRAL_HEADER_SIG = 0x02014b50
    EOCD_SIG = 0x06054b50
    EOCD_SIG_BYTES = "PK\x05\x06".b
    ZIP64_LOCATOR_SIG_BYTES = "PK\x06\x07".b

    LOCAL_HEADER_SIZE = 30
    CENTRAL_HEADER_SIZE = 46
    EOCD_MIN_SIZE = 22
    MAX_COMMENT_SIZE = 0xFFFF

    VERSION_NEEDED = 20
    VERSION_MADE_BY_UNIX = (3 << 8) | 20
    FLAG_UTF8 = 0x0800
    EXT_ATTR_FILE = 0o100644 << 16
    EXT_ATTR_DIR = (0o040755 << 16) | 0x10

    MAX_U16 = 0xFFFF
    MAX_U32 = 0xFFFFFFFF

    LOCAL_PACK = "VvvvvvVVVvv"
    CENTRAL_PACK = "VvvvvvvVVVvvvvvVV"
    EOCD_PACK = "VvvvvVVv"
  end
end
