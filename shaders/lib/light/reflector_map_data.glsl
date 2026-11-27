/*
 * 反射体の面の凹凸 (テクスチャの明るさのラプラシアンの 4 段のミップと、テクセルごとの小さな面の傾きと明るさ)。ブロック x 55 uvec4。添字 j は SSBO の lightMasks の REFLECTOR_MAP_BASE からの位置
 * tools/gen_block_properties.py が tools/reflector_maps.json から生成する。手で編集しない
 * 中身の意味は lib/buffers/block_data.glsl の lightMasks。ブロックの順は lib/surface/reflector_light.glsl の reflectorMapIndex
 */
#ifndef LIGHT_REFLECTOR_MAP_DATA_GLSL
#define LIGHT_REFLECTOR_MAP_DATA_GLSL

//@include "/lib/settings/surface.glsl"

// NVIDIA の GLSL は 1 つの switch に case が 256 個より多いと、どの case も 0 を返す (コンパイルは通る)。SWITCH_CASES 個ずつの switch に分ける
uvec4 reflectorMapStatic(int j) {
    if (j <= 127) {
        switch (j) {
            case 0: return uvec4(0x074949CEu, 0x07101717u, 0x32F00E07u, 0xC5322121u);
            case 1: return uvec4(0xCABA8149u, 0xD8DFC3CAu, 0xD5EBDAD6u, 0x32ABD5D5u);
            case 2: return uvec4(0x0202D80Eu, 0xFBFB0202u, 0xEEF9FE00u, 0x3CBAEEEEu);
            case 3: return uvec4(0x2525F259u, 0x23252525u, 0x30021510u, 0x40F92525u);
            case 4: return uvec4(0xD9D9A01Cu, 0xEED2D9D9u, 0xEE00E4EBu, 0x33BAEEEEu);
            case 5: return uvec4(0x0202D80Eu, 0x00070202u, 0xEEEE0000u, 0x33BAEEEEu);
            case 6: return uvec4(0x1E25F259u, 0x1510231Eu, 0x2530020Eu, 0x40F92525u);
            case 7: return uvec4(0xEED2A01Cu, 0xE4EBE7E7u, 0xEEEEF900u, 0x33BAEEEEu);
            case 8: return uvec4(0xFB02D80Eu, 0xFBFBFBFBu, 0xF9F9F9F4u, 0x33BAEEEEu);
            case 9: return uvec4(0x2525F259u, 0x1E252525u, 0x02151023u, 0x40F92530u);
            case 10: return uvec4(0xD9D9A01Cu, 0xEED2D9D9u, 0x00E4EBE7u, 0x33BAEEEEu);
            case 11: return uvec4(0x0202D80Eu, 0x00020202u, 0xEE000000u, 0x33BAEEEEu);
            case 12: return uvec4(0x2525F259u, 0x10231E25u, 0x30020E15u, 0x40F92525u);
            case 13: return uvec4(0xD9D9A01Cu, 0xEBE7EED2u, 0xEEF900E4u, 0x33BAEEEEu);
            case 14: return uvec4(0xE3E3B821u, 0xD3DCDCE3u, 0xCCCCD5D3u, 0x3D98CCCCu);
            case 15: return uvec4(0x3B2B2B07u, 0x57323B3Bu, 0x3D572957u, 0x233D3D3Du);
            case 16: return uvec4(0xEBC1D1FBu, 0xEE0E0EDBu, 0x1B23D663u, 0x71BDF3F2u);
            case 17: return uvec4(0xD3BE82FAu, 0x3783DED4u, 0xEE1CBB3Du, 0x6CD73A0Au);
            case 18: return uvec4(0x322DF15Fu, 0x62E7EB1Au, 0xCFC286FAu, 0x3788DBDBu);
            case 19: return uvec4(0xD3DE813Au, 0x5CB0E4C6u, 0x6D5F4032u, 0x6717565Du);
            case 20: return uvec4(0x50DDDF2Au, 0x40C595E8u, 0x2F8BAC00u, 0x7F231828u);
            case 21: return uvec4(0x60EC3481u, 0x3D90406Bu, 0x3C523D6Au, 0x00000000u);
            case 22: return uvec4(0xC840EAAAu, 0xE840C840u, 0xE840E840u, 0xE840E840u);
            case 23: return uvec4(0xE840E840u, 0xC840E840u, 0xC840C840u, 0xEA96C840u);
            case 24: return uvec4(0x4000C021u, 0x40004000u, 0x40004000u, 0x30003000u);
            case 25: return uvec4(0x20003000u, 0x20002000u, 0x20002000u, 0xC01F2000u);
            case 26: return uvec4(0x2000C021u, 0x23402340u, 0x23402340u, 0x22402240u);
            case 27: return uvec4(0x218021C0u, 0x224020C0u, 0x22402240u, 0xA01F2000u);
            case 28: return uvec4(0x00009021u, 0x0E400E40u, 0x0E400E40u, 0x0F7E0E40u);
            case 29: return uvec4(0x1F401F7Eu, 0xF0061006u, 0xF000F000u, 0x901FF000u);
            case 30: return uvec4(0x4000C021u, 0x4E804E80u, 0x4E804E80u, 0x3E834E83u);
            case 31: return uvec4(0x3F433F40u, 0x2DC02F43u, 0x2DC02DC0u, 0xA01F2000u);
            case 32: return uvec4(0x2000C021u, 0x23402340u, 0x23402340u, 0x21C02280u);
            case 33: return uvec4(0x21C021C0u, 0x22402240u, 0x22402240u, 0xA01F2000u);
            case 34: return uvec4(0x00009021u, 0x0F400E40u, 0x0F7E0F40u, 0x1F401F7Eu);
            case 35: return uvec4(0x10061000u, 0xF000F006u, 0xF000F000u, 0x901FF000u);
            case 36: return uvec4(0x4000C021u, 0x3E834E83u, 0x3E803E80u, 0x3F433F40u);
            case 37: return uvec4(0x2F402F43u, 0x2DC02DC0u, 0x2DC02DC0u, 0xA01F2000u);
            case 38: return uvec4(0x2000C021u, 0x22402340u, 0x22402240u, 0x22402240u);
            case 39: return uvec4(0x20C02180u, 0x20C020C0u, 0x22402240u, 0xA01F2000u);
            case 40: return uvec4(0x00009021u, 0x0E400E40u, 0x0E400E40u, 0x0F400E40u);
            case 41: return uvec4(0x1F7E0F7Eu, 0x10061F40u, 0xF000F006u, 0x901FF000u);
            case 42: return uvec4(0x4000C021u, 0x4E804E80u, 0x4E804E80u, 0x3E834E83u);
            case 43: return uvec4(0x3F403E80u, 0x2F433F43u, 0x2DC02DC0u, 0xA01F2000u);
            case 44: return uvec4(0x2000C021u, 0x23402340u, 0x23402340u, 0x21C02340u);
            case 45: return uvec4(0x21C021C0u, 0x224021C0u, 0x22402240u, 0xA01F2000u);
            case 46: return uvec4(0x00009021u, 0x0E400E40u, 0x0F400E40u, 0x1F7E0F7Eu);
            case 47: return uvec4(0x10001F40u, 0xF0061006u, 0xF000F000u, 0x901FF000u);
            case 48: return uvec4(0x4000C021u, 0x4E804E80u, 0x3E834E83u, 0x3F403E80u);
            case 49: return uvec4(0x2F433F43u, 0x2DC02F40u, 0x2DC02DC0u, 0xA01F2000u);
            case 50: return uvec4(0x2000C021u, 0x20002000u, 0x20002000u, 0x20002000u);
            case 51: return uvec4(0x20002000u, 0x20002000u, 0x20002000u, 0xA01F2000u);
            case 52: return uvec4(0xC7C0C5AAu, 0xC7C0C7C0u, 0xC7C0C7C0u, 0xA7C0C7C0u);
            case 53: return uvec4(0xC7C0A7C0u, 0xA7C0A7C0u, 0xA7C0A7C0u, 0xA596A7C0u);
#if REFLECTOR_CAUSTIC_STRENGTH != 100
            case 54: return uvec4(0x27482A32u, 0x00003A66u, 0x439A185Au, 0x28313ECDu);
#else
            case 54: return uvec4(0x27482A32u, 0x00003A66u, 0x00000000u, 0x00000000u);
#endif
            case 55: return uvec4(0xDDBEF2C9u, 0xC2F2BEC2u, 0xE6D5A181u, 0xE6C5F1BCu);
            case 56: return uvec4(0xB62C17F2u, 0x53FDEC3Eu, 0x1735002Cu, 0x58E8F707u);
            case 57: return uvec4(0x27A226C1u, 0xE5E532E0u, 0x19F2F61Au, 0x170FDC17u);
            case 58: return uvec4(0xF11137C5u, 0xE53FDC0Fu, 0x2618D9EDu, 0x2206F612u);
            case 59: return uvec4(0xE02B11CDu, 0x00F71AFFu, 0xB0F7F42Du, 0x1FD1240Eu);
            case 60: return uvec4(0x0815D7D1u, 0x0009EEF7u, 0x15B00A1Cu, 0x4FE824E5u);
            case 61: return uvec4(0xFDC429CDu, 0xDD12E611u, 0xFF222B0Au, 0x0D15F6DCu);
            case 62: return uvec4(0x08EB2ED5u, 0x1800F625u, 0x0522FEA9u, 0x1531F217u);
            case 63: return uvec4(0xEE242395u, 0x24F635EEu, 0x05E000EBu, 0x2FDECF1Eu);
            case 64: return uvec4(0x0E092389u, 0x2DF4C7FEu, 0x051B1CEDu, 0x5DD71C0Cu);
            case 65: return uvec4(0x220E13BDu, 0xDBD0E713u, 0xFFE4ED24u, 0x41CA220Au);
            case 66: return uvec4(0xB90019E9u, 0xED1B1A30u, 0xF6C71F09u, 0x26E818FFu);
            case 67: return uvec4(0x360802A4u, 0x050C1AB0u, 0xEE0319F8u, 0x4819F6E6u);
            case 68: return uvec4(0xF6EEF6DEu, 0xFCFC0524u, 0xF612F819u, 0x29CE1209u);
            case 69: return uvec4(0xFBCE31DFu, 0x1204DFE9u, 0x0EFCFED2u, 0x41C6D1EBu);
            case 70: return uvec4(0x394142C1u, 0xF7323939u, 0x131A5151u, 0x42423B40u);
            case 71: return uvec4(0xF9C6B1E3u, 0xF4CB0A92u, 0x0F17E8F5u, 0x1F0C43EBu);
            case 72: return uvec4(0x0FF322BAu, 0x1B208136u, 0xF41EDFE8u, 0x3BDF3FE6u);
            case 73: return uvec4(0x18E051A2u, 0x04111EEEu, 0xC5210FEBu, 0x142BB228u);
            case 74: return uvec4(0x1BFE03ADu, 0x30D1F017u, 0x152A3812u, 0x391A2631u);
            case 75: return uvec4(0x13CFC581u, 0x43F12FADu, 0x23F105E3u, 0x323E5B00u);
            case 76: return uvec4(0x4C270C81u, 0x3EB53F88u, 0x3BF63D4Du, 0x00000000u);
            case 77: return uvec4(0x2AC04039u, 0x48404935u, 0x490B4AC0u, 0x42262AC0u);
            case 78: return uvec4(0x695A7CF9u, 0x1F002F19u, 0x19402B40u, 0x1EB52940u);
            case 79: return uvec4(0x11C0202Bu, 0x62C72E67u, 0x268012D2u, 0xE48811D7u);
            case 80: return uvec4(0x164807F0u, 0xE538E3D0u, 0x103805F0u, 0xD2F913D5u);
            case 81: return uvec4(0x12394D75u, 0x249261F9u, 0x01C7200Fu, 0x1C081438u);
            case 82: return uvec4(0x1E400E00u, 0xD0080E14u, 0x1238E22Cu, 0xFDA6020Bu);
            case 83: return uvec4(0x0012403Du, 0x200017F1u, 0x101011C7u, 0x1230E200u);
            case 84: return uvec4(0x20081239u, 0xE8480C57u, 0x0438EE38u, 0xF0260E03u);
            case 85: return uvec4(0x1A9A4035u, 0x21F80039u, 0x0008100Fu, 0x02080E00u);
            case 86: return uvec4(0x13E9E438u, 0x4C0F2AB2u, 0xE2380C1Eu, 0xF2AE103Au);
            case 87: return uvec4(0x40124021u, 0x11C01A8Eu, 0x1E081200u, 0x0E080008u);
            case 88: return uvec4(0x0522EE00u, 0x158E45F8u, 0xEE081E10u, 0xD0260405u);
            case 89: return uvec4(0x15844035u, 0x12164000u, 0x12000400u, 0x10000000u);
            case 90: return uvec4(0xD0080894u, 0x0430E7F4u, 0x0E101400u, 0xFDA1E303u);
            case 91: return uvec4(0x02124C7Du, 0x02101780u, 0x0438E000u, 0x042A0000u);
            case 92: return uvec4(0x0D1F4E00u, 0xE23CDE08u, 0x0E04E538u, 0xF021DC03u);
            case 93: return uvec4(0x001F7C7Du, 0x0238E400u, 0xEC400E08u, 0xE2380E00u);
            case 94: return uvec4(0x020815B8u, 0xE00C0F08u, 0x122CD130u, 0xF2A11B0Bu);
            case 95: return uvec4(0x001F73F3u, 0xE338E008u, 0x2C380229u, 0xEC081C57u);
            case 96: return uvec4(0xE0080400u, 0xEE04EE00u, 0xE52CDF00u, 0xD2A11005u);
            case 97: return uvec4(0x001F46B3u, 0xDC00EE0Cu, 0x16E9E32Cu, 0x1E172400u);
            case 98: return uvec4(0x0030E208u, 0x0C101A40u, 0xD030ED0Cu, 0xD02E1201u);
            case 99: return uvec4(0x0E0F2033u, 0x1F0C0E38u, 0xD53CDC14u, 0x0400E6F4u);
            case 100: return uvec4(0xE329E008u, 0x1E0F2230u, 0xED000C10u, 0xD1B10405u);
            case 101: return uvec4(0x1E1A4025u, 0xE2380E10u, 0xDF141F04u, 0xE23CD03Cu);
            case 102: return uvec4(0xD038E104u, 0x123805ECu, 0x0E101008u, 0xC021EE13u);
            case 103: return uvec4(0x140724ABu, 0x0E101E08u, 0xED00E208u, 0xE004EF00u);
            case 104: return uvec4(0xEF3CDE00u, 0x0438E238u, 0x0E380200u, 0xD0391C0Du);
            case 105: return uvec4(0xE5401036u, 0x03481578u, 0x01480140u, 0xEE38E148u);
            case 106: return uvec4(0xE2880040u, 0xE338E100u, 0x14F804F0u, 0xC18016DBu);
            case 107: return uvec4(0xDA5C2BBAu, 0xD980DB80u, 0xD980D980u, 0x0840DA73u);
            case 108: return uvec4(0xC87FD853u, 0xDBC7DA79u, 0xC000CC47u, 0xC961CE40u);
#if REFLECTOR_CAUSTIC_STRENGTH != 100
            case 109: return uvec4(0x2C622A32u, 0x00003A66u, 0x43009815u, 0x2B924466u);
#else
            case 109: return uvec4(0x2C622A32u, 0x00003A66u, 0x00000000u, 0x00000000u);
#endif
            case 110: return uvec4(0x111111EFu, 0x11071111u, 0xF9111107u, 0x09FE07F9u);
            case 111: return uvec4(0xBCBCBC11u, 0xA9E4B3BCu, 0x04A5B3DBu, 0x43BFB9FAu);
            case 112: return uvec4(0x3A44B311u, 0x313A4444u, 0x142C2345u, 0x3AB64A19u);
            case 113: return uvec4(0xE430E407u, 0xCCB3BCB3u, 0xF1ECECF1u, 0x3AC041B9u);
            case 114: return uvec4(0xB344B311u, 0x3A444444u, 0x3C232222u, 0x44814BB0u);
            case 115: return uvec4(0xBC44B311u, 0xCBD4BC44u, 0x3DA0E4E4u, 0x2CE025E9u);
            case 116: return uvec4(0xB33ADA07u, 0x0614D444u, 0x33DB1C1Cu, 0x22F01BDBu);
            case 117: return uvec4(0xDA30DA07u, 0xBD06CB3Au, 0x33B9FB0Eu, 0x22F01BD1u);
            case 118: return uvec4(0xD03AA911u, 0x0E1CE430u, 0x11112403u, 0x2CC81BF9u);
            case 119: return uvec4(0xC227DA07u, 0xED1CE430u, 0x1BD12524u, 0x2CC81B07u);
            case 120: return uvec4(0xF13CB907u, 0xF1CDA023u, 0x33DBD103u, 0x22F029A7u);
            case 121: return uvec4(0xF22EFFF9u, 0x1B293D46u, 0x41331B11u, 0x22F029B0u);
            case 122: return uvec4(0x9C28B407u, 0xEFF9E893u, 0xB0A707EFu, 0x2CD625F7u);
            case 123: return uvec4(0x3D24F1F9u, 0x1B111B3Du, 0x29291B1Bu, 0x3AB24125u);
            case 124: return uvec4(0xC8FAD1F0u, 0xC8F0F0C8u, 0xF0F0C8D2u, 0x4C87B2D6u);
            case 125: return uvec4(0x2C223509u, 0x2C22222Cu, 0x22222C2Cu, 0xEF4C3A2Cu);
            case 126: return uvec4(0xD4C299EFu, 0x31CBC4AFu, 0xF0CB64C8u, 0x0A23FF55u);
            case 127: return uvec4(0xF152CBCBu, 0x0FED1EDDu, 0x81F100E6u, 0x6FF7D5FFu);
        }
    }
    if (j <= 255) {
        switch (j) {
            case 128: return uvec4(0xF6F4F0BAu, 0x12320068u, 0xEB1140D2u, 0x728244F8u);
            case 129: return uvec4(0x2BBAF0C2u, 0xF14D8225u, 0x3C57563Cu, 0x0BF17818u);
            case 130: return uvec4(0x13E08ED3u, 0x68CFA8A3u, 0x3168D7C5u, 0x18267F37u);
            case 131: return uvec4(0x501F1081u, 0x43F944EFu, 0x42424298u, 0x00000000u);
            case 132: return uvec4(0xF840FE38u, 0xF840F840u, 0xF840F840u, 0xF840F840u);
            case 133: return uvec4(0xF840F840u, 0xFA00F840u, 0xF840FA00u, 0xD1C0F848u);
            case 134: return uvec4(0x78A2F021u, 0x70007000u, 0x70097000u, 0x70005000u);
            case 135: return uvec4(0x70375200u, 0x10157015u, 0x52341034u, 0xB1D55ADFu);
            case 136: return uvec4(0x7240F021u, 0xF240F79Eu, 0xF000F000u, 0xF248FDC0u);
            case 137: return uvec4(0xF578D300u, 0xF000F540u, 0xD76BFD08u, 0xB0155007u);
            case 138: return uvec4(0x5000F021u, 0x58A2F000u, 0x70007037u, 0x50157009u);
            case 139: return uvec4(0x10001E0Cu, 0x12341000u, 0xD0005AD1u, 0xB0155DC7u);
            case 140: return uvec4(0x7DC0F021u, 0x7DC0F000u, 0xF000F79Eu, 0xFDC0F000u);
            case 141: return uvec4(0xFD00FD00u, 0xD46BFAC8u, 0xD0375300u, 0xB01E7307u);
            case 142: return uvec4(0x7240F021u, 0x7000F000u, 0x78A2F000u, 0x7AC97AC0u);
            case 143: return uvec4(0x5DF75DC9u, 0xD0157ADDu, 0xD0001300u, 0xB0091787u);
            case 144: return uvec4(0x5240F021u, 0x7240F037u, 0x702BF000u, 0x500C5249u);
            case 145: return uvec4(0x1334130Cu, 0xD00C5251u, 0xD0091000u, 0xB000F247u);
            case 146: return uvec4(0x5DC0F021u, 0x5240F000u, 0x726BF037u, 0x730C5300u);
            case 147: return uvec4(0x14741255u, 0xD00C5551u, 0xD0091240u, 0xB000FDC7u);
            case 148: return uvec4(0x7000F021u, 0x5000F009u, 0x5277F000u, 0x1549130Cu);
            case 149: return uvec4(0xD440F451u, 0xD000F300u, 0xD037F240u, 0xB0091DC7u);
            case 150: return uvec4(0x5240F021u, 0x5300F200u, 0x5DF7F000u, 0x10111D0Cu);
            case 151: return uvec4(0xDBEFD011u, 0xD0091DC0u, 0xD037FAC0u, 0xB0091247u);
            case 152: return uvec4(0x5308F021u, 0x1338D20Cu, 0x776BF22Bu, 0x14555455u);
            case 153: return uvec4(0x1037F000u, 0xD0341451u, 0xD0155AC0u, 0xB000F247u);
            case 154: return uvec4(0x1008F028u, 0x1AC0DE00u, 0xD540D891u, 0xD240D540u);
            case 155: return uvec4(0xD240D000u, 0xD8E3DD00u, 0xD0155300u, 0xB000FDC7u);
            case 156: return uvec4(0x5000F021u, 0x7462F037u, 0x101E7015u, 0xF000F009u);
            case 157: return uvec4(0xF02BF000u, 0x500C502Bu, 0xD000175Du, 0xB0091AC7u);
            case 158: return uvec4(0x1308F028u, 0xD540D011u, 0xD240D540u, 0xDDC0D000u);
            case 159: return uvec4(0xDDC0DDC0u, 0xD540D540u, 0xD8E3D000u, 0xB0155AC7u);
            case 160: return uvec4(0x1600F228u, 0x11F7F1C0u, 0xF1C911C9u, 0x11F7F1F7u);
            case 161: return uvec4(0x11C911C0u, 0xF1F7F1C9u, 0x51EB11EBu, 0xBE5E77DFu);
            case 162: return uvec4(0xB247D007u, 0xB240B000u, 0xB000B240u, 0xB240B000u);
            case 163: return uvec4(0xB240B240u, 0xB000B000u, 0xB540B240u, 0xDE79B7B9u);
#if REFLECTOR_CAUSTIC_STRENGTH != 100
            case 164: return uvec4(0x2A472A32u, 0x00003A66u, 0x41001BC3u, 0x2C194766u);
#else
            case 164: return uvec4(0x2A472A32u, 0x00003A66u, 0x00000000u, 0x00000000u);
#endif
            case 165: return uvec4(0xFD00FFC4u, 0xFAF20A0Fu, 0xF5020FF7u, 0x37DCF702u);
            case 166: return uvec4(0xB1BAD2FFu, 0xDAD1F5EBu, 0xEDBAD8C4u, 0x59A7BCFFu);
            case 167: return uvec4(0x2639BA06u, 0xF412D524u, 0x202D131Bu, 0x59AB1518u);
            case 168: return uvec4(0x0E26B1FDu, 0x05F012CDu, 0x11FF07F6u, 0x50CF03E7u);
            case 169: return uvec4(0xF012EB0Fu, 0xFB05F009u, 0xF6030F0Fu, 0x43A410F6u);
            case 170: return uvec4(0x00F8EC0Au, 0x16080AF0u, 0xDEE60B0Fu, 0x3B0AFE03u);
            case 171: return uvec4(0xF009D1F2u, 0xFEF10010u, 0x0BE6DE0Bu, 0x3EED1107u);
            case 172: return uvec4(0x10F9D1F2u, 0x0A0AF600u, 0x0F0BFEF6u, 0x4CD319F8u);
            case 173: return uvec4(0x0010E40Fu, 0xF60A0AF6u, 0x0FF90AF6u, 0x36CC0C00u);
            case 174: return uvec4(0xF608CF07u, 0xF6FE120Au, 0xF100000Au, 0x36D8E228u);
            case 175: return uvec4(0x0AF1FBF5u, 0x0BDEE61Au, 0x1AF900F9u, 0x44F1F6D7u);
            case 176: return uvec4(0x1AFE07EDu, 0x070BE6E6u, 0xD730EA07u, 0x44EC03E6u);
            case 177: return uvec4(0xDE0BF7F3u, 0x11FE0BE6u, 0xFEE21319u, 0x36D11603u);
            case 178: return uvec4(0xF6D126EAu, 0x1111FE03u, 0xF6FEF1FEu, 0x3BCC1916u);
            case 179: return uvec4(0xE60BC9D8u, 0xD3EDF6E1u, 0xECECD3CCu, 0x5881CCD1u);
            case 180: return uvec4(0x3749372Eu, 0x4C3E3B2Eu, 0x4444363Eu, 0x0B604336u);
            case 181: return uvec4(0xB01884DEu, 0x27C2E3C6u, 0xD1B74DA1u, 0x1FC85815u);
            case 182: return uvec4(0x25E8D819u, 0x50DBA93Au, 0x1107E4A8u, 0x771DF6D3u);
            case 183: return uvec4(0xED22F1EDu, 0x1FF30D01u, 0xF2C30A00u, 0x728A0207u);
            case 184: return uvec4(0x29CA9210u, 0xFAFCA9FEu, 0x6A5C7F36u, 0x4B127221u);
            case 185: return uvec4(0xEE169ABFu, 0x7FC50BAFu, 0x10DDB9EBu, 0x3F1A7845u);
            case 186: return uvec4(0x25342781u, 0x4075438Fu, 0x3F564000u, 0x00000000u);
            case 187: return uvec4(0xF840FA69u, 0xF846F840u, 0xE87AE846u, 0xF840F87Au);
            case 188: return uvec4(0xE846F846u, 0xE840E840u, 0xF87AE93Au, 0xAF00F857u);
            case 189: return uvec4(0x5965F021u, 0x6E8C6EBBu, 0x39393C0Cu, 0x5C405C79u);
            case 190: return uvec4(0x3E875E87u, 0x100A300Au, 0x5DF01EB0u, 0xA0165A9Fu);
            case 191: return uvec4(0x6EFAF021u, 0x147C1555u, 0x503A2E70u, 0x334A31C7u);
            case 192: return uvec4(0xF3CC140Fu, 0xE1BAE3C6u, 0x236AFF30u, 0xA01651DFu);
            case 193: return uvec4(0x633AF1A1u, 0x2DB01F11u, 0x31C75EBAu, 0x228A3186u);
            case 194: return uvec4(0xF0061189u, 0xFC37FD00u, 0x213A2DF7u, 0xA00F31DFu);
            case 195: return uvec4(0x3330E1A1u, 0x3EBA2D80u, 0x318631C0u, 0x1249228Au);
            case 196: return uvec4(0xFEBAF186u, 0x2C7C1C77u, 0x127A2104u, 0xA116359Cu);
            case 197: return uvec4(0x3E6AEEA1u, 0x30003E80u, 0x218A3186u, 0xF0061009u);
            case 198: return uvec4(0x1C71FEBAu, 0x310A3DB6u, 0xF30C124Fu, 0x9100E59Bu);
            case 199: return uvec4(0x5E71FEA1u, 0x31863007u, 0x20002186u, 0x1E842004u);
            case 200: return uvec4(0x3F361DF6u, 0x13CF328Au, 0xE186F18Cu, 0x903AEE94u);
            case 201: return uvec4(0x51F1F1A1u, 0x2186318Du, 0x21042000u, 0x1F3C1104u);
            case 202: return uvec4(0x22842F3Cu, 0xF1861289u, 0xEE80F006u, 0x9F00FD14u);
            case 203: return uvec4(0x31F0E1A1u, 0x20002186u, 0x11042104u, 0x2F3C1F3Cu);
            case 204: return uvec4(0x11042104u, 0xFE861006u, 0xFC3AF000u, 0xAF0C1E97u);
            case 205: return uvec4(0x32B0E021u, 0x21042006u, 0x1DBC1104u, 0x21042DBCu);
            case 206: return uvec4(0x10001104u, 0x1E861000u, 0x2DFAFC7Cu, 0xA10C119Fu);
            case 207: return uvec4(0x13F0E021u, 0x11042100u, 0x3DB61DB6u, 0x124A310Au);
            case 208: return uvec4(0x10001180u, 0x1DB61180u, 0x210F3C7Cu, 0x9106F19Fu);
            case 209: return uvec4(0xF1B4E025u, 0x1DB6113Au, 0x328A3DB6u, 0xF30613CFu);
            case 210: return uvec4(0x1180F33Au, 0x3F31FF36u, 0x124F328Au, 0x9F06FE9Fu);
            case 211: return uvec4(0xF1B4E029u, 0x3F361F31u, 0x13CF328Au, 0xE186F30Cu);
            case 212: return uvec4(0xF030E03Au, 0x22842EB7u, 0xF18013C9u, 0xAF0C1DD7u);
            case 213: return uvec4(0xE030E030u, 0x23C42330u, 0xF30C13C9u, 0xEEBAE186u);
            case 214: return uvec4(0x1EBAFD34u, 0x12461240u, 0xFDF7F006u, 0xA1102D97u);
            case 215: return uvec4(0xF400E425u, 0xF7FAE7C0u, 0xE6C6F706u, 0xF534E53Au);
            case 216: return uvec4(0x170615FAu, 0xF7FAF7C6u, 0x25F615F7u, 0x911637DFu);
            case 217: return uvec4(0xA004AEBCu, 0xA03C9E80u, 0x9004A184u, 0x903C9E80u);
            case 218: return uvec4(0xA304A1BCu, 0x91BC9184u, 0xA244A33Cu, 0x9F3C93C4u);
#if REFLECTOR_CAUSTIC_STRENGTH != 100
            case 219: return uvec4(0x29102A32u, 0x00003A66u, 0x40669D2Fu, 0x2A104466u);
#else
            case 219: return uvec4(0x29102A32u, 0x00003A66u, 0x00000000u, 0x00000000u);
#endif
            case 220: return uvec4(0xFCFD00C1u, 0xFAF30409u, 0xF2FD09F9u, 0x3ADAF9FEu);
            case 221: return uvec4(0xB4C0C700u, 0xD5C9FDEEu, 0xEBC0DDBEu, 0x5FA1B7FEu);
            case 222: return uvec4(0x2334C003u, 0xFA18CA27u, 0x1E291519u, 0x5FA3181Cu);
            case 223: return uvec4(0x1023B4FCu, 0x04F318C3u, 0x130209F3u, 0x53D202E6u);
            case 224: return uvec4(0xF30FEE09u, 0xF704F30Cu, 0xF5FE1111u, 0x46A70BF7u);
            case 225: return uvec4(0x00F9F104u, 0x1A0409F3u, 0xE4EA0411u, 0x420403FEu);
            case 226: return uvec4(0xF30CC9F3u, 0xFCF3000Du, 0x04EAE407u, 0x44E90E0Au);
            case 227: return uvec4(0x0DFFC9F3u, 0x0909F700u, 0x1107FEF7u, 0x50D515F9u);
            case 228: return uvec4(0x000DEB09u, 0xF70909F7u, 0x11F709F7u, 0x3BC60F00u);
            case 229: return uvec4(0xF707D402u, 0xF7FE0F09u, 0xEF000009u, 0x3BD3E129u);
            case 230: return uvec4(0x09F3F7F2u, 0x07E4EA16u, 0x16F700F7u, 0x49F0F5DBu);
            case 231: return uvec4(0x16FC0AE9u, 0x0A04EAEAu, 0xDB32E60Au, 0x49ECFEEAu);
            case 232: return uvec4(0xE407FAEFu, 0x0E0304EAu, 0xFEE11715u, 0x3BCB1AFEu);
            case 233: return uvec4(0xF5D323E7u, 0x0E0E03FEu, 0xF3FCEF03u, 0x40C81A1Au);
            case 234: return uvec4(0xE604CBD0u, 0xD5E9F0E2u, 0xECECCFC6u, 0x5D81C8CBu);
            case 235: return uvec4(0x3A4F3A33u, 0x50444233u, 0x49493B42u, 0x0B64473Bu);
            case 236: return uvec4(0xA9178CD7u, 0x27BBE1C7u, 0xDBB143A9u, 0x1FCA5512u);
            case 237: return uvec4(0x1FEFDC16u, 0x55D6AE3Au, 0x0D06EAA1u, 0x7B19F7D6u);
            case 238: return uvec4(0xEF1DF1F0u, 0x1EF50AFFu, 0xF3CB05FCu, 0x788B0405u);
            case 239: return uvec4(0x24C8940Au, 0xFAFAA5FEu, 0x6F5E7F38u, 0x53137921u);
            case 240: return uvec4(0xED1299C0u, 0x7FC809B1u, 0x14D6BAE6u, 0x441B7A44u);
            case 241: return uvec4(0x27322581u, 0x40674340u, 0x3F483FE4u, 0x00000000u);
            case 242: return uvec4(0xF840FA69u, 0xF845F840u, 0xE87BE845u, 0xF840F87Bu);
            case 243: return uvec4(0xE845F845u, 0xE840E840u, 0xF87BE8BBu, 0xAF00F857u);
            case 244: return uvec4(0x59E7F021u, 0x5E8B5EBEu, 0x39373C4Bu, 0x5C805CB7u);
            case 245: return uvec4(0x3EC95E89u, 0x10083008u, 0x5DAF1EEFu, 0xA0175A5Fu);
            case 246: return uvec4(0x5FBAF021u, 0x143D14D3u, 0x503B2DEFu, 0x33883249u);
            case 247: return uvec4(0xF38C144Eu, 0xE1BBE385u, 0x23A9FF71u, 0xA017525Fu);
            case 248: return uvec4(0x52FAF161u, 0x2E2F1F50u, 0x32495EFBu, 0x22083145u);
            case 249: return uvec4(0xF006118Au, 0xFC76FD00u, 0x20FB2DB6u, 0xA00E325Fu);
            case 250: return uvec4(0x32F1E161u, 0x3EFB2E00u, 0x31453240u, 0x128A2208u);
            case 251: return uvec4(0xFEBAF186u, 0x2CBD1CB6u, 0x12BB20C3u, 0xA114351Eu);
            case 252: return uvec4(0x3DECEEE1u, 0x30003EC0u, 0x21483145u, 0xF006100Au);
            case 253: return uvec4(0x1CB2FEBAu, 0x30C83E38u, 0xF30C128Eu, 0x9100E51Bu);
            case 254: return uvec4(0x5DF2FEE1u, 0x31453009u, 0x20002145u, 0x1E832003u);
            case 255: return uvec4(0x3F781DB8u, 0x138E3208u, 0xE145F18Cu, 0x903BEED6u);
        }
    }
    {
        switch (j) {
            case 256: return uvec4(0x5272F161u, 0x2145314Eu, 0x20C32000u, 0x1F7D10C3u);
            case 257: return uvec4(0x22032F7Du, 0xF186120Au, 0xEEC0F005u, 0x9F00FD16u);
            case 258: return uvec4(0x3271E161u, 0x20002145u, 0x10C320C3u, 0x2F7D1F7Du);
            case 259: return uvec4(0x10C320C3u, 0xFE861006u, 0xFC7AF000u, 0xAF0C1E97u);
            case 260: return uvec4(0x3231E021u, 0x20C32005u, 0x1E3D10C3u, 0x20C32E3Du);
            case 261: return uvec4(0x100010C3u, 0x1E861000u, 0x2DBAFCBDu, 0xA10C119Fu);
            case 262: return uvec4(0x13B1E021u, 0x10C320C0u, 0x3E381E38u, 0x128830C8u);
            case 263: return uvec4(0x10001180u, 0x1E381180u, 0x20CE3CBDu, 0x9105F19Fu);
            case 264: return uvec4(0xF1B4E025u, 0x1E3810FAu, 0x32083E38u, 0xF306138Eu);
            case 265: return uvec4(0x1180F33Au, 0x3F72FF78u, 0x128E3208u, 0x9F05FE9Fu);
            case 266: return uvec4(0xF174E029u, 0x3F781F72u, 0x138E3208u, 0xE145F30Cu);
            case 267: return uvec4(0xF031E03Bu, 0x22032EB6u, 0xF180138Au, 0xAF0C1D97u);
            case 268: return uvec4(0xE031E02Eu, 0x23832331u, 0xF30C138Au, 0xEEFBE145u);
            case 269: return uvec4(0x1EBAFD34u, 0x12861280u, 0xFDB6F006u, 0xA10F2E17u);
            case 270: return uvec4(0xF480E4A5u, 0xF7FBE7C0u, 0xE6C5F785u, 0xF5B4E5BBu);
            case 271: return uvec4(0x178615FAu, 0xF7FAF7C6u, 0x25F815F6u, 0x911437DFu);
            case 272: return uvec4(0xA004AEFCu, 0xA03C9EC0u, 0x9004A144u, 0x903C9EC0u);
            case 273: return uvec4(0xA304A1BCu, 0x917C9144u, 0xA284A33Cu, 0x9F3C9384u);
#if REFLECTOR_CAUSTIC_STRENGTH != 100
            case 274: return uvec4(0x29292A32u, 0x00003A66u, 0x40669DD9u, 0x2A24441Au);
#else
            case 274: return uvec4(0x29292A32u, 0x00003A66u, 0x00000000u, 0x00000000u);
#endif
        }
    }
    return uvec4(0u);
}

#endif
