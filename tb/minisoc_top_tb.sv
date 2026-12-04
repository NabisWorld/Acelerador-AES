`timescale 1ns/1ps
// Semana 7: teste end-to-end. Estimulos exclusivamente pelas portas de topo.
// Vetores independentes gerados offline com cryptography AES; CTR do guia:
// AES(KEY, IV XOR zero_extend(counter64)), incremento modulo 2^64.

module minisoc_top_tb;

    // -------------------------------------------------------------------------
    // Sinais e Instanciação do DUT
    // -------------------------------------------------------------------------
    logic        clk         = 0;
    logic        rst_n       = 1;
    logic        spi_sclk    = 0;
    logic        spi_cs_n    = 1;
    logic        spi_mosi    = 0;
    logic        mem_clk     = 0;
    logic        mem_i_wr_en = 0;
    logic [31:0] mem_i_data  = 0;
    logic [9:0]  mem_i_addr  = 0;
    wire         spi_miso;
    wire  [31:0] mem_o_data;

    minisoc_top dut (.*);

    always #0.25 clk = ~clk;

    // -------------------------------------------------------------------------
    // Parâmetros Locais
    // -------------------------------------------------------------------------
    localparam logic [5:0] NUM     = 6'h0A,
                           CTRL    = 6'h0B,
                           STATUS  = 6'h0C,
                           VERSION = 6'h0D,
                           SYSCTRL = 6'h0E,
                           SYSSTAT = 6'h0F;

    localparam logic [127:0] KEY = 128'h000102030405060708090a0b0c0d0e0f,
                             IV  = 128'h00112233445566778899aabbccddeeff;

    localparam logic [63:0] COUNTER = 64'hfffffffffffffffe;

    // -------------------------------------------------------------------------
    // Variáveis de Controle e Métricas do Testbench
    // -------------------------------------------------------------------------
    int          checks          = 0;
    int          errors          = 0;
    int          cases           = 0;
    int          passed          = 0;
    int          before_errors   = 0;
    int          spi_frames      = 0;
    int          ext_writes      = 0;
    int          ext_reads       = 0;
    int          starts          = 0;
    int          aes_writes      = 0;
    int          start_base;
    int          write_base;
    logic [31:0] last_status;
    bit          monitor_enable  = 0;
    realtime     last_sys_edge   = 0.0;
    int          period_samples  = 0;
    realtime     expected_period = 0.0;

    initial begin
        #2_000_000;
        $fatal(1, "[TIMEOUT] global watchdog");
    end

    // -------------------------------------------------------------------------
    // Tasks Auxiliares de Verificação
    // -------------------------------------------------------------------------
    task automatic check(input logic ok, input string msg);
        checks++;
        if (ok !== 1'b1) begin
            errors++;
            $display("[FAIL] %0t %s", $time, msg);
        end
    endtask

    task automatic begin_case(input string name);
        cases++;
        before_errors = errors;
        $display("\nTEST %0d: %s", cases, name);
    endtask

    task automatic end_case;
        if (errors == before_errors) begin
            passed++;
            $display("[PASS] TEST %0d", cases);
        end else begin
            $display("[FAIL] TEST %0d", cases);
        end
    endtask

    // -------------------------------------------------------------------------
    // Monitores Diagnósticos (Somente Leitura; Não Governam Estímulos)
    // -------------------------------------------------------------------------
    always @(posedge dut.sys_clk) begin
        if (rst_n && monitor_enable) begin
            check(dut.pll_locked === 1'b1, "sys_clk edge without PLL lock");

            if (expected_period > 0.0 && last_sys_edge > 0.0) begin
                check(
                    ($realtime - last_sys_edge >= expected_period - 0.002) &&
                    ($realtime - last_sys_edge <= expected_period + 0.002),
                    "PLL period"
                );
                period_samples++;
            end

            if (dut.aes_start === 1'b1) begin
                starts++;
                check(dut.rst_sys_n && dut.aes_grant && !dut.aes_busy, "START authorization");
            end

            if (dut.aes_wr_en === 1'b1 && dut.aes_grant === 1'b1) begin
                aes_writes++;
            end
        end
        last_sys_edge = $realtime;
    end

    always @(negedge dut.pll_locked) begin
        last_sys_edge = 0.0;
    end

    always @(posedge clk) begin
        if (rst_n && monitor_enable) begin
            check(!(dut.ext_grant && dut.aes_grant), "mutual exclusion");
        end
    end

    // -------------------------------------------------------------------------
    // Drivers SPI (Mode 0, MSB-first, 25 MHz; Leitura em Duas Transações)
    // -------------------------------------------------------------------------
    task automatic frame(input logic [39:0] tx, output logic [39:0] rx);
        rx       = '0;
        spi_cs_n = 0;
        #2.3;

        for (int i = 39; i >= 0; i--) begin
            spi_mosi = tx[i];
            #20;
            rx       = {rx[38:0], spi_miso};
            spi_sclk = 1;
            #20;
            spi_sclk = 0;
        end

        #1;
        spi_cs_n = 1;
        spi_mosi = 0;
        spi_frames++;

        // CS precisa permanecer alto entre frames, inclusive READ -> NOP.
        // Mesmo intervalo utilizado pelo testbench SPI aprovado da Semana 5.
        #2;
        check(spi_miso === 1'b0, "MISO zero with CS inactive");
    endtask

    task automatic wr(input logic [5:0] addr, input logic [31:0] value);
        logic [39:0] rx;
        frame({1'b0, addr, 1'b0, value}, rx);
        check(rx === 40'd0, "SPI write response");
    endtask

    task automatic rd(input logic [5:0] addr, output logic [31:0] value);
        logic [39:0] rx;
        frame({1'b1, addr, 1'b0, 32'd0}, rx);
        check(rx === 40'd0, "SPI read request response");

        frame(40'hfe00000000, rx);
        check(rx[39:32] === 8'd0, "SPI read header");
        value = rx[31:0];
    endtask

    task automatic expect_reg(input logic [5:0] addr, input logic [31:0] expected);
        logic [31:0] value;
        rd(addr, value);
        check(value === expected, $sformatf("reg %h exp=%h got=%h", addr, expected, value));
    endtask

    task automatic poll_reg(input logic [5:0] addr, input logic [31:0] mask, input logic [31:0] expected);
        logic [31:0] value;
        for (int i = 0; i < 80; i++) begin
            rd(addr, value);
            if ((value & mask) === expected) return;
        end
        $fatal(1, "[TIMEOUT] reg=%h exp=%h mask=%h got=%h", addr, expected, mask, value);
    endtask

    task automatic poll_result(input int n, input bit invalid, input logic [31:0] previous);
        logic [31:0] value;
        logic [31:0] expected;

        expected = invalid ? ((previous & 32'h00000ffa) | 32'h4) : ((32'(n) << 3) | 32'h2);

        for (int i = 0; i < 80; i++) begin
            rd(STATUS, value);
            check(value[31:12] === 20'd0, "status reserved bits");

            if (!invalid) begin
                check(value[2] === 1'b0, "valid operation ERROR=0");
                check(value[11:3] <= n, "BLOCKS_DONE bounded");
            end

            if (value === expected) begin
                last_status = value;
                return;
            end
        end
        $fatal(1, "[TIMEOUT] AES_STATUS exp=%h got=%h", expected, value);
    endtask

    // -------------------------------------------------------------------------
    // Drivers de Memória (200 MHz, Amostragem Após NBA de 2ps)
    // mem_clk permanece baixo entre transações e durante troca de owner.
    // -------------------------------------------------------------------------
    task automatic mem_write(input int addr, input logic [31:0] value);
        mem_i_addr  = 10'(addr);
        mem_i_data  = value;
        mem_i_wr_en = 1;
        #2.5;
        mem_clk = 1;
        #2.5;
        mem_clk = 0;
        ext_writes++;
    endtask

    task automatic mem_read(input int addr, input logic [31:0] expected);
        mem_i_addr  = 10'(addr);
        mem_i_wr_en = 0;
        #2.5;
        mem_clk = 1;
        #0.002;
        check(mem_o_data === expected, $sformatf("RAM[%0d] exp=%h got=%h", addr, expected, mem_o_data));
        #2.498;
        mem_clk = 0;
        ext_reads++;
    endtask

    // -------------------------------------------------------------------------
    // Vetores de Teste Criptográficos
    // -------------------------------------------------------------------------
    function automatic logic [127:0] plaintext(input int i);
        return IV ^ 128'(i);
    endfunction

    function automatic logic [127:0] ciphertext(input int mode, input int i);
        case (mode)
            0: begin
                case (i)
                    0:   return 128'h69c4e0d86a7b0430d8cdb78070b4c55a;
                    1:   return 128'hc32d9c183e5b132e3e43fd740aa1290f;
                    2:   return 128'h327af5c66e172adb3388c61503a63922;
                    3:   return 128'hce46eb4cbdba1935b15a1105fc2c57c0;
                    4:   return 128'h96fcb84bd96828a4472715f933fa8cd2;
                    5:   return 128'hb9fcb77e29aa246bac091d4767056de9;
                    6:   return 128'hf7a12fbd205557f9077a2bb33a0fca6c;
                    7:   return 128'hdd3af4e117daa9e8570fae2f17308556;
                    8:   return 128'he1652838797c199108e372e60af74585;
                    9:   return 128'had37a9e8e955ef8ed829d932495a6081;
                    10:  return 128'h54ede1b56eff8410d7bedc5d0e35efb1;
                    11:  return 128'hc18cdda3fcb0a9e1ca353a646242f536;
                    12:  return 128'h3439be118fbfbec1ca9d566bf78c9139;
                    13:  return 128'h73aaa6b8f1c9a17cad608c117abb6008;
                    14:  return 128'h7e4435bbcdb1ca399ff46ffd28b64d39;
                    15:  return 128'hf00b22fa8ed9c26fbd6a3a691f9c3fc6;
                    16:  return 128'hf45504ea409a3650331d08023e758cb5;
                    17:  return 128'h3c6edf2fad64932cee081dfa40e41607;
                    18:  return 128'h6069225b9e4c41c7f75c69163e08b8ed;
                    19:  return 128'h38fb6e04f4880decee1ab377994ef0a8;
                    20:  return 128'h2d573bbc00c736bd9ce67dba7dd129ad;
                    21:  return 128'h80a03b497d8d422b29d8ce1f4d43ceb8;
                    22:  return 128'h6ae834db37c0e0d121f91cefe3f02fa3;
                    23:  return 128'h6ec417dfecd3a1792c20be519e57bd4a;
                    24:  return 128'h666aa292d091b2f380dc199399895687;
                    25:  return 128'h05d404596b6e76798c0f9fa777dfd21a;
                    26:  return 128'h4ac1947e2830f18d59a6ed30d9b59fdf;
                    27:  return 128'h36768d9ad5be9b642207b5cbd7ca0218;
                    28:  return 128'haaed08a4f41092c41dd534e00244d261;
                    29:  return 128'he3c71c8c2f57bc74aa4c3477265ede8a;
                    30:  return 128'hd4bdcc386c1bb449b89a06d8c644a8cd;
                    31:  return 128'h16edb8d87d49fc05dd29e1d5b6edd28e;
                    32:  return 128'h4c558e610c73228f1d6ac0fad4e0b8b7;
                    33:  return 128'h30fcbc6f727192f89be6b52adf8a4242;
                    34:  return 128'h62d932d8919142856a312e3e233bd7b2;
                    35:  return 128'hfba4f2508f357104fec96b6963d88552;
                    36:  return 128'h3c5b791848a7dbadf8f1839daf0582db;
                    37:  return 128'h5fbfa8ccc4089fbd94d6026a9c6a0384;
                    38:  return 128'h1e8c56c87ef730fa53d3c4a567caa760;
                    39:  return 128'hb2763e5bf487fd1bbf44db53eedfb040;
                    40:  return 128'h7665d19a174795689a69f5142f1262a7;
                    41:  return 128'h8b0db12d84fdfda8a96845162783d3d4;
                    42:  return 128'hcab5713ec5cc251b5e1f8d7f26fb62de;
                    43:  return 128'h84ece78597caf1c1c06e17693ec8ee01;
                    44:  return 128'h51c1f9f1f5df440b6e8fb51e0ba5fdbe;
                    45:  return 128'h51e90ad462912ba242b37cfcb5a2a4ff;
                    46:  return 128'hd0c0d52ed4ca499187b7ec2c4a2151ed;
                    47:  return 128'h7d2da96779cd5ff09978b531dfbc1aff;
                    48:  return 128'h07cc2618c72ee60144298a2754284394;
                    49:  return 128'h1c3bd4d99b4d616ebc8b6fb205955510;
                    50:  return 128'hcd121e9c06b5edcc6b80fd668ed4a7bb;
                    51:  return 128'h3e64a719c7483d348dc98057fcca7bdb;
                    52:  return 128'h11f209b992093792090828f091844d54;
                    53:  return 128'h1484aa664a5db7078a0c185d63e12581;
                    54:  return 128'h0f48831ec5223436f16ab3840ce419ac;
                    55:  return 128'h6e1ff01cb314d9dbf876cfaa1f2e8ba1;
                    56:  return 128'h5c8744f0e97605d072014925f79aba1c;
                    57:  return 128'hab05489871101de2a0321a96d6f88203;
                    58:  return 128'h20e9cd50720edefe2f60e10aec22d148;
                    59:  return 128'h6769a82e741f0998fd87b3b47073158c;
                    60:  return 128'hc18b46444868e9413cfc3a533bfb2562;
                    61:  return 128'h76fd58822372d44646893e9cb03a4bdc;
                    62:  return 128'h58f48d8e57d221458d9e9e52df5a6cef;
                    63:  return 128'h37b792c080c6e28dc9cb7db6c2e37255;
                    64:  return 128'h278371237dd49ab6e817b62c82efc96f;
                    65:  return 128'h133bfc9248cd69df7ed0c5432e00e3ea;
                    66:  return 128'h577776157eade0c5740eaa1b6510bd72;
                    67:  return 128'h52e1b87b5eff28f1035d84a920f47fd3;
                    68:  return 128'h94086d93bae41bfc7db6b0d4744c8991;
                    69:  return 128'h9c722d2a514ac5b09b12fce7007de68e;
                    70:  return 128'h5fd8fccf1d68d81b08c04e0ab5834f9d;
                    71:  return 128'hf43fd35ef7794a5dd0cc28aed70554e8;
                    72:  return 128'hd1d83c64246eecce5e0446db4ada440c;
                    73:  return 128'h17be31ae208f4d6cce8c69b1246f469f;
                    74:  return 128'hb7123fa863fc568448b5bab7e5a1368e;
                    75:  return 128'h5fa66bd2b7251779d27dee44d2b58ba3;
                    76:  return 128'hd07153adc3208caf7e25e67e4b957f0a;
                    77:  return 128'hd759a62385f6bdc037aea550f90665e6;
                    78:  return 128'hbe67e08a39b49cba26241d0d47261c73;
                    79:  return 128'h0dcb7ca37db68370db81166fcadb40fa;
                    80:  return 128'h8b8900a73fdb6ffa07c1a66424c197c0;
                    81:  return 128'haaa8c6efdb0a6c6e88b5e6fcb67d686d;
                    82:  return 128'hede143bccb25fd4eb48bde74e17d6bfb;
                    83:  return 128'he64ff16ac49a0393d782bfbfb60fe9f2;
                    84:  return 128'hb59bd7e13fc0ae1ffd5ed2bf0d0746c6;
                    85:  return 128'h033a9dbaf5727992dcdb08df1ee095fb;
                    86:  return 128'ha88556852891928d71d3678df89d5435;
                    87:  return 128'hb14632c4cc278453ce073f80c48f9863;
                    88:  return 128'h7b61ca4726e7377319ab955cfb2c0b23;
                    89:  return 128'he8b347978bf8ea42cc3e39ff5f795f80;
                    90:  return 128'h0b3be2ba5c5979a6321ba0919b5e23b3;
                    91:  return 128'h0fc56a7f247c8c55c0cdad7b0e4fba8b;
                    92:  return 128'h85bf8078153275a129dea36383bd30a1;
                    93:  return 128'hc10f950895d5ae5b069fa9a1cc3e77a2;
                    94:  return 128'h8962bb9e3f6dad03953b23a43f67fda4;
                    95:  return 128'h5ece3ad0776d9d10eacf467cc26253cd;
                    96:  return 128'haffac2ec1ec87f1978ed48b7a0394823;
                    97:  return 128'h2189d4560bc7e9973d4d7682916c15c5;
                    98:  return 128'h6a50b1ceaa73fbbdd6d63ccddaef0841;
                    99:  return 128'h2fd0aa3a85149c5261653bedcb495c3c;
                    100: return 128'h6110e2703e9275078344bc247a060293;
                    101: return 128'hcd9e58611066493ce9c6f81bdb12756a;
                    102: return 128'he6b3f869a405ea7f9fe114f7005b463b;
                    103: return 128'h601b6f356d7fad70f76e3346cfbae9f0;
                    104: return 128'h6c3bf6637df772eea98c56e1d2fac496;
                    105: return 128'h69bc61f97386453a42aca2a239e44962;
                    106: return 128'h42f4c737dd6bdcf942c4859aa2c42992;
                    107: return 128'h6f9e5bb9133a11a14e7579ed3c7cf7ab;
                    108: return 128'h675bc903724703e3dd5cda151810b064;
                    109: return 128'hd5895d07019c77889cc5a92ef9e3bfba;
                    110: return 128'ha1c0946ae1af0b35012a1f9798ac1afe;
                    111: return 128'hda823acb3e243476d9c99f53fe23bb94;
                    112: return 128'hf0974d5c2e5824b26235376612cff353;
                    113: return 128'h645c035164a13fa4ff3591625cfb67af;
                    114: return 128'h9a9082e9ed99f2ddf00c4f44c98d10c9;
                    115: return 128'h1e533718af31f5cf1cb47a4fe27b5d13;
                    116: return 128'h19fe910e34f3384c68e1fe40c69946ae;
                    117: return 128'h39ae7882f1bc0b537087c604da274ff7;
                    118: return 128'h93a7b0f18c04c8cfede263b2dd341fd3;
                    119: return 128'h8f9267aacbb1fef74851a4ea027acea6;
                    120: return 128'h8f4f28e4d356cc766cf0438a32aa2503;
                    121: return 128'hd7c2d7206af0e7cbbd1daec35bc7c253;
                    122: return 128'h8dedcc7ab6bd44fabd02b2a1a9810145;
                    123: return 128'h400a0de8ce4ffdd51db52992ae4b579a;
                    124: return 128'h506acb1e4fd7a416e83f215e1ae06a08;
                    125: return 128'h107dd3804bc9fd4a0b9fb0d9524328a3;
                    126: return 128'h7426e96c3cee8670cf0d0b0bbad7ebfb;
                    127: return 128'haa61bfa62915a98d042b6d8aace91585;
                    128: return 128'h36172a62cd5a53291f4f33c27665a5d2;
                    129: return 128'h80503783ead71a1ab4788be963aed002;
                    130: return 128'h3dc7c1a860658f5868086abc664f56d4;
                    131: return 128'hb65a4f7fca42614cb4288f825e39d335;
                    132: return 128'h278812aed6879e8427e201392dcfd780;
                    133: return 128'h3666d82d3dc765cf1c03b68c7f5c5f94;
                    134: return 128'hcaee397ccf373b69f9bd76675ad80bb3;
                    135: return 128'h7552d49508e27c1640f697d8fe03115f;
                    136: return 128'hdc1849bc3c7cf2a0a3d775072ce787a4;
                    137: return 128'h7c2653156fa1318de043492d1e3ed37e;
                    138: return 128'hb2ba3b0a6dbd749fd11b08c941e66e99;
                    139: return 128'h2ac06a001d2d9d81cde429a641db48a1;
                    140: return 128'h12d8cf36feabf1b315919d1e653dd852;
                    141: return 128'hbb38f263926035ea3673e266797d7db8;
                    142: return 128'hd638196a7ee43c1ff9e3e728c5eb68c7;
                    143: return 128'h13062dd8a4ae90d4815e298f62a118d5;
                    144: return 128'h5b7fbb4818f652955b893df76a0de66e;
                    145: return 128'h1e1c21f1c340442920974b19924c156d;
                    146: return 128'h462f2806327b97c6eb5daa3b228c874c;
                    147: return 128'hc5c42a19181723ff7208d351b93f6b36;
                    148: return 128'h3e8b2d77843cdb363621f84a50165d8b;
                    149: return 128'ha4b8fbbc747eea5508203a6448ea0408;
                    150: return 128'ha4c44d2b7ac309a92a69a7875979b7f9;
                    151: return 128'hafd29439b322d12b3a3e07ad3c4e3312;
                    152: return 128'hc76ed0330df3322df7284aa55cc827d4;
                    153: return 128'hac9588f8f9b58565049268a72167b4ef;
                    154: return 128'h0152a177a988290bde52ea6fa61fa8b6;
                    155: return 128'h585a3689100d48cee1710a44871b699a;
                    156: return 128'hfb99d409c390908fae856a395a567d2c;
                    157: return 128'he99a7faa8790543b3ff4e9f5441dcf2e;
                    158: return 128'h3b0dbc3bfd621078b367da210e957c13;
                    159: return 128'hb4fcd5633192bd67739b376e98f5dbbf;
                    160: return 128'h6909967c20852440caf82abcb76aea4f;
                    161: return 128'hbee19320f6f79e40f3b71afe9b8bc8b5;
                    162: return 128'h615b36057a47755d6381d43a38e99157;
                    163: return 128'haa60b8261ac5fc2725abb2091bf281f4;
                    164: return 128'h72140bfe1f763eaf838d78cd8984f866;
                    165: return 128'h2bc06438ee84dc2f6d11a0defbbe5706;
                    166: return 128'hfdc4921b7a7f5e8a579a144cfaedae3c;
                    167: return 128'hfb284bc3a438f9249d57594cf1ee55c3;
                    168: return 128'h303c4ae29993a1adfafa24a3b4897e42;
                    169: return 128'h578f57599f17b0dc7fffa31a2c441362;
                    170: return 128'hd487a4d380e364986b37962960ee3a84;
                    171: return 128'h9869df45a0f87fd1b80e842c49d9f5c2;
                    172: return 128'hefa8d5bf1d5f80a8cedf202b7ebe097b;
                    173: return 128'h6e65ccf542729a9140cc3c111efb0283;
                    174: return 128'h9e2d381de57c554958de139635140922;
                    175: return 128'h4fe85df5702bffd0441c92162d01feca;
                    176: return 128'h7c662df36e3303d352010e57ddbbea8f;
                    177: return 128'h12fa1ea9f59d1405dc2fea6464260cc3;
                    178: return 128'h7e4093968375da18caf3c0508f480215;
                    179: return 128'he75de3fdb5b7e5077cd5f31bea872792;
                    180: return 128'h92dd22280de0f328b48f2f32c58ebd28;
                    181: return 128'hb1155128414ea8f71ba79669c2665626;
                    182: return 128'h5a69a1aeb5c733ed95b17ec3f661ed02;
                    183: return 128'h7936ebcbee7118834f2f0603052c8c85;
                    184: return 128'h0727c655de18037cd48489d1f1179d3d;
                    185: return 128'hbcb1c1a683ff6d678ca9dd4f3a6d99a7;
                    186: return 128'h1d25a3d070795dc34427a83d50ecf41c;
                    187: return 128'ha97cf29d687116ec743b27a990818de2;
                    188: return 128'hb9e7315f2a362ef4a4d027a522c97a69;
                    189: return 128'h3116b85c2c84e5eab44b791d87a9da3b;
                    190: return 128'h35f0381274edf6009eb07011bb8de1a9;
                    191: return 128'hd7a2f261d0cfdc313657d168c57e3301;
                    192: return 128'h37f98ad25b01acd30eacf06e6ad931c2;
                    193: return 128'h34d60499e6c9fa3063682f6ca7ba9faa;
                    194: return 128'ha64210081ea92485831954362abc7feb;
                    195: return 128'hadecd166eebbada73628eae339f65663;
                    196: return 128'hbd37aeaabe637262d1608cc6ff2563a3;
                    197: return 128'hd47aaf76635e1a80611873d3e64517a9;
                    198: return 128'hc348daeb37afd21d88ad87cbd83d207a;
                    199: return 128'he41db5ac7338e3d459cfadd2237d566a;
                    200: return 128'h0e34fe54df913d9415db1b06bcb1abaf;
                    201: return 128'h42a503bf856af6da89a7e44e480006b7;
                    202: return 128'hb3ef597e02a4585f168a874441c37fcc;
                    203: return 128'haaf3e6177131bdb5e69f91651e44f6a2;
                    204: return 128'h1a7f7fa75b7c4d31837645635aa75294;
                    205: return 128'h39842992ad9d9a1b9c8d59ee3f2e1614;
                    206: return 128'h30af552207bb241293fffdc618edec23;
                    207: return 128'he70d4f5d1801a1a9e61e1373b87b322e;
                    208: return 128'h7da96d8baf0d288f427e498bfa3bde7d;
                    209: return 128'he4d12ed233dc3133dabd3b02eabe7bfd;
                    210: return 128'h9e59a94a5dae8f0f41dc46e284cb4386;
                    211: return 128'h0286b76887fd2a8a1c4b4524915c17ba;
                    212: return 128'hfe94c80426c95b1750400d0f939649e2;
                    213: return 128'hf0190a3a82bbe9b71ed42599f47b4008;
                    214: return 128'h25952e93645f23f388ed107de93c6ac1;
                    215: return 128'hda0b94629c60db3861f09697b8c7df34;
                    216: return 128'h415f51613bfcab09bd7a08b479e69b69;
                    217: return 128'h24e13f956c35754e6154afe3db875925;
                    218: return 128'h91b5aa75972ade689e8bc5564b1b3c5b;
                    219: return 128'h8e25f759825e6c895722bd4267e07354;
                    220: return 128'hf2adc285696409d1ab210519837e00a6;
                    221: return 128'hc9b75fc507bc9e6570977361ddb4638a;
                    222: return 128'h8c3c8e7de35fd6597a5e889c6a794762;
                    223: return 128'h77c73fcb6565144168e39d6ae93b2753;
                    224: return 128'h38c9be2dca6544deea4b229ffa1332ec;
                    225: return 128'hbeb224cf56ba91a387b3ec45e1f08561;
                    226: return 128'h5c4238f41edd3a51b4ca78c9b08ef2c3;
                    227: return 128'h2a4e246e23d9f31bd3624a72c8643b66;
                    228: return 128'h616d316baa7f529e383bb0eefbf2256f;
                    229: return 128'hcc57f5ed1642a71dee8069ecbd7b65d6;
                    230: return 128'h7654be30a979cb4790212fcc69c2e2dd;
                    231: return 128'ha58afb90003dbe88832368403ba58053;
                    232: return 128'h47817c05dd32032e4c21430022cf078e;
                    233: return 128'h620dc5714275125bf571d83c991fb372;
                    234: return 128'h303d627f23418e5fdef1fed9e998e8db;
                    235: return 128'h98c79242ef4bd0bade5e34213dcdc4c3;
                    236: return 128'h64348ae9483c00d0d10f5a21722e7cd8;
                    237: return 128'hc60aa5ffef8d38fa223fcff9a00d174c;
                    238: return 128'h4e26396f52c5500d167ef85f26248571;
                    239: return 128'hfe1c78b9452475919209c493809a7917;
                    240: return 128'hf36d70dbcc134078662101a896de4a37;
                    241: return 128'h2f693dfdcb3e3c40fc6c65350f3b1064;
                    242: return 128'h003e07ff2f40362a61c15f21a9f3e057;
                    243: return 128'haa0ea6eac4a5fb58953b98fe08176b58;
                    244: return 128'hbd016d0c4b04658bb67e6216e2791708;
                    245: return 128'h470a8e337081cfed5c550fc2fba180a8;
                    246: return 128'h833f421d3c5ce5d55e442fce36751697;
                    247: return 128'h7166a219788080eea39a3df8b9447af1;
                    248: return 128'h1c8b357a7b2ea1d423bd0b8e39508441;
                    249: return 128'h6dcd61818ae2026e622e4317e751d82b;
                    250: return 128'h1c9cb7aa3e296943e45ada7d57402f1d;
                    251: return 128'h64d572066e3738fce5d2280e5c768f58;
                    252: return 128'h810820f1f1985d013658396b74f302d6;
                    253: return 128'h1db3bc184460ccf16eebb7084355aa2c;
                    254: return 128'h77a0785a36a150ed8831ce8aef66ded4;
                    255: return 128'h7c99f42b6ee503309c6c1a67e97ac242;
                    default: return 'x;
                endcase
            end
            1: begin
                case (i)
                    0:   return 128'hc6a13b37878f5b826f4f8162a1c8d879;
                    1:   return 128'h09242d38b47655a787988125f4d1d8ba;
                    2:   return 128'hd06201ef3bb9775aebcda8a1489599fb;
                    default: return 'x;
                endcase
            end
            5: begin
                case (i)
                    0:   return 128'hf1a56b1bbc9bd3fa23555055d8ea7a20;
                    1:   return 128'h7c4e8f7a80e869dc8fded4a769e30b78;
                    2:   return 128'h69d5c2eb2e2e624750541d3bbc692ba7;
                    default: return 'x;
                endcase
            end
            default: return 'x;
        endcase
    endfunction

    // -------------------------------------------------------------------------
    // Tasks de Operação de Alto Nível (Blocos, Configuração, PLL e Fluxos AES)
    // -------------------------------------------------------------------------
    task automatic write_block(input int i, input logic [127:0] b);
        for (int w = 0; w < 4; w++) begin
            mem_write(4 * i + w, b[127 - 32 * w -: 32]);
        end
    endtask

    task automatic read_block(input int i, input logic [127:0] b);
        for (int w = 0; w < 4; w++) begin
            mem_read(4 * i + w, b[127 - 32 * w -: 32]);
        end
    endtask

    task automatic program_config(input int mode, input bit decrypt, input int n);
        for (int w = 0; w < 4; w++) begin
            wr(6'(w), KEY[127 - 32 * w -: 32]);
        end

        if (mode != 0) begin
            for (int w = 0; w < 4; w++) begin
                wr(6'(4 + w), IV[127 - 32 * w -: 32]);
            end
        end

        if (mode == 5) begin
            wr(6'h08, COUNTER[63:32]);
            wr(6'h09, COUNTER[31:0]);
        end

        wr(NUM, 32'(n));
        wr(CTRL, (32'(mode) << 2) | (32'(decrypt) << 1));
    endtask

    task automatic pll_on(input int div);
        expected_period = 0.0;
        last_sys_edge   = 0.0;
        wr(SYSCTRL, (32'(div) << 2) | 2);
        poll_reg(SYSSTAT, 1, 1);
        expected_period = 0.5 * (2 ** div);
        last_sys_edge   = 0.0;
        period_samples  = 0;
    endtask

    task automatic pll_off(input int div);
        expected_period = 0.0;
        wr(SYSCTRL, 32'(div) << 2);
        poll_reg(SYSSTAT, 1, 0);
        check(dut.sys_clk === 1'b0 && dut.rst_sys_n === 1'b0, "PLL stopped and operational reset asserted");
    endtask

    // 14 passos: sem leitura de SYSTEM_CONTROL ou espera por grant apos passo 13.
    task automatic run_aes(input int mode, input bit decrypt, input int n, input int div);
        logic [31:0]  cfg;
        logic [127:0] b;

        begin_case($sformatf("14 steps mode=%0d decrypt=%0d blocks=%0d div=%0d", mode, decrypt, n, div));
        cfg = (32'(mode) << 2) | (32'(decrypt) << 1);

        wr(SYSCTRL, 32'(div) << 2); // 1

        for (int i = 0; i < n; i++) begin // 2
            b = decrypt ? ciphertext(mode, i) : plaintext(i);
            write_block(i, b);
        end

        if (n < 256) begin
            mem_write(1023, 32'hca11ab1e); // sentinel outside region
        end

        program_config(mode, decrypt, n); // 3..7
        pll_on(div);                      // 8..9
        wr(SYSCTRL, (32'(div) << 2) | 3); // 10

        start_base = starts;
        write_base = aes_writes;
        wr(CTRL, cfg | 1);                // 11
        poll_result(n, 0, 0);             // 12

        check(starts == start_base + 1, "exactly one consumed START");
        check(aes_writes == write_base + 4 * n, "exactly four AES writes per block");
        check(period_samples > 0, "PLL period exercised");

        wr(SYSCTRL, (32'(div) << 2) | 2); // 13

        for (int i = 0; i < n; i++) begin // 14: first access follows SPI write directly
            b = decrypt ? plaintext(i) : ciphertext(mode, i);
            read_block(i, b);
        end

        if (n < 256) begin
            mem_read(1023, 32'hca11ab1e);
        end

        expect_reg(CTRL, cfg);
        expect_reg(STATUS, last_status);
        pll_off(div);
        expect_reg(STATUS, last_status);
        end_case();
    endtask

    task automatic invalid_config(input int mode, input int n);
        logic [31:0] saved;

        begin_case($sformatf("Invalid/unsupported mode=%0d blocks=%0d", mode, n));
        saved = last_status;

        wr(SYSCTRL, 0);
        write_block(0, IV);
        program_config(mode, 0, n);
        pll_on(0);
        wr(SYSCTRL, 3);

        start_base = starts;
        write_base = aes_writes;
        wr(CTRL, (32'(mode) << 2) | 1);
        poll_result(n, 1, saved);

        check(starts == start_base + 1, "invalid command delivered once");
        check(aes_writes == write_base, "invalid command does not write RAM");

        wr(SYSCTRL, 2);
        read_block(0, IV);
        pll_off(0);
        expect_reg(STATUS, last_status);
        end_case();
    endtask

    // -------------------------------------------------------------------------
    // Sequência Principal de Testes
    // -------------------------------------------------------------------------
    initial begin
        begin_case("Global reset, first memory edge, SPI bootstrap and W1P");
        #1;
        rst_n = 0;
        #10;
        rst_n = 1;

        mem_write(100, 32'h13579bdf);
        monitor_enable = 1;
        mem_read(100, 32'h13579bdf);

        expect_reg(VERSION, 32'h00010000);
        expect_reg(NUM, 0);
        expect_reg(SYSCTRL, 0);
        expect_reg(SYSSTAT, 0);
        expect_reg(STATUS, 0);

        start_base = starts;
        wr(CTRL, 32'h14);
        expect_reg(CTRL, 32'h14);
        check(starts == start_base, "START=0 does not execute");

        for (int i = 0; i < 11; i++) begin
            wr(6'(i), 32'h12345678 ^ 32'(i));
            expect_reg(6'(i), 32'h12345678 ^ 32'(i));
        end
        end_case();

        run_aes(0, 0, 1, 0);
        run_aes(0, 1, 1, 1);
        run_aes(1, 0, 3, 2);
        run_aes(1, 1, 3, 3);
        run_aes(5, 0, 3, 3);
        run_aes(5, 1, 3, 0);
        run_aes(0, 0, 256, 3);
        run_aes(0, 1, 256, 2);

        invalid_config(0, 0);
        invalid_config(0, 257);
        invalid_config(6, 1);
        invalid_config(7, 1);
        invalid_config(2, 1);
        invalid_config(3, 1);
        invalid_config(4, 1);

        // A valid operation after ERROR must clear it and replace sticky result.
        run_aes(0, 0, 1, 1);

        begin_case("Reservation canceled with PLL stopped");
        wr(SYSCTRL, 1);
        expect_reg(SYSSTAT, 0);
        wr(SYSCTRL, 0);
        mem_write(100, 32'h2468ace0);
        mem_read(100, 32'h2468ace0);
        end_case();

        begin_case("Deferred shutdown until external ownership restored");
        pll_on(3);
        wr(SYSCTRL, 15);
        wr(SYSCTRL, 13);
        expect_reg(SYSSTAT, 1);
        expected_period = 0.0;
        wr(SYSCTRL, 12);
        poll_reg(SYSSTAT, 1, 0);
        mem_read(100, 32'h2468ace0);
        expect_reg(STATUS, last_status);
        end_case();

        begin_case("Global reset retains RAM and clears visible status");
        monitor_enable = 0;
        rst_n = 0;
        #10;
        rst_n = 1;
        #1;
        monitor_enable = 1;
        mem_read(100, 32'h2468ace0);
        expect_reg(STATUS, 0);
        expect_reg(SYSCTRL, 0);
        expect_reg(SYSSTAT, 0);
        expect_reg(VERSION, 32'h00010000);
        end_case();

        $display("================================================");
        $display("MINISOC TOP - END-TO-END VERIFICATION SUMMARY");
        $display("Total test cases : %0d", cases);
        $display("Passed cases     : %0d", passed);
        $display("Failed cases     : %0d", cases - passed);
        $display("Total checks     : %0d", checks);
        $display("Passed checks    : %0d", checks - errors);
        $display("Failed checks    : %0d", errors);
        $display("SPI frames=%0d external writes=%0d reads=%0d AES starts=%0d writes=%0d",
                 spi_frames, ext_writes, ext_reads, starts, aes_writes);

        if (errors == 0 && passed == 20) begin
            $display("MINISOC TOP VERIFICATION: PASS");
            $finish;
        end else begin
            $fatal(1, "MINISOC TOP VERIFICATION: FAIL");
        end
    end

endmodule