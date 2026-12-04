`timescale 1ns/1ps

// ============================================================================
// MiniSoC AES - Semana 6
// Testbench de controle do AES Engine.
// Verificacao de configuracoes invalidas, status, protecao durante BUSY,
// integridade da memoria e reset.
// ============================================================================

module minisoc_aes_top_control_tb;

    // ============================================================
    // 1. Constantes do testbench
    // ============================================================

    localparam int MEMORY_WORDS = 1024;
    localparam int WORDS_PER_BLOCK = 4;
    localparam int MAX_BLOCKS = 256;
    localparam real CLK_PERIOD = 10.0;
    localparam int TIMEOUT_BASE = 100;
    localparam int TIMEOUT_PER_BLOCK = 100;

    localparam int CONFIG_WORDS = 18;
    localparam int CAPTURE_TEST_BLOCKS = 2;
    localparam int CAPTURE_TEST_WORDS = CAPTURE_TEST_BLOCKS * WORDS_PER_BLOCK;
    localparam int TOTAL_CONTROL_CASES = 20;
    localparam int BASELINE_ONE_BLOCK_CYCLES = 42;
    localparam int OBSERVATION_CYCLES = 50;
    localparam logic [31:0] MEMORY_PATTERN = 32'hA5A50000;
    // Vetor de referencia AES-128 ECB
    localparam logic [127:0] REF_KEY =
        128'h2B7E151628AED2A6ABF7158809CF4F3C;
    localparam logic [127:0] REF_PLAINTEXT =
        128'h6BC1BEE22E409F96E93D7E117393172A;
    localparam logic [127:0] REF_CIPHERTEXT =
        128'h3AD77BB40D7A3660A89ECAF32466EF97;

    // ============================================================
    // 2. Modos de operacao
    // ============================================================

    localparam logic [2:0] MODE_ECB = 3'b000;
    localparam logic [2:0] MODE_CBC = 3'b001;
    localparam logic [2:0] MODE_PCBC = 3'b010;
    localparam logic [2:0] MODE_CFB = 3'b011;
    localparam logic [2:0] MODE_OFB = 3'b100;
    localparam logic [2:0] MODE_CTR = 3'b101;
    localparam logic [2:0] MODE_RESERVED_6 = 3'b110;
    localparam logic [2:0] MODE_RESERVED_7 = 3'b111;

    // ============================================================
    // 3. Clock e reset
    // ============================================================

    logic clk_i;
    logic rst_n_i;

    // ============================================================
    // 4. Interface de configuracao
    // ============================================================

    logic         start_i;

    logic [127:0] cfg_key_i;
    logic [127:0] cfg_iv_i;
    logic [63:0]  cfg_counter_i;

    logic [31:0]  cfg_num_blocks_i;
    logic [2:0]   cfg_mode_i;
    logic         cfg_decrypt_i;

    // ============================================================
    // 5. Interface de status
    // ============================================================

    logic         busy_o;
    logic         done_o;
    logic         error_o;

    logic [8:0]   blocks_done_o;

    // ============================================================
    // 6. Interface com a memoria
    // ============================================================

    logic [9:0]   mem_addr_o;
    logic [31:0]  mem_wdata_o;
    logic         mem_wr_en_o;
    logic [31:0]  mem_rdata_i;

    // Controle de ownership da memoria
    logic         mem_sel_aes_i;

    // Interface externa controlada pelo testbench
    logic [9:0]   ext_addr_i;
    logic [31:0]  ext_wdata_i;
    logic         ext_wr_en_i;
    logic [31:0]  ext_rdata_o;

    // ============================================================
    // 7. Contadores de verificacao
    // ============================================================

    int total_checks = 0;
    int passed_checks = 0;
    int failed_checks = 0;
    int total_control_cases = 0;
    int passed_control_cases = 0;
    int failed_control_cases = 0;

    // Arrays para os vetores de dois blocos
    logic [31:0] capture_config [0:CONFIG_WORDS-1];
    logic [31:0] capture_input [0:CAPTURE_TEST_WORDS-1];
    logic [31:0] capture_expected [0:CAPTURE_TEST_WORDS-1];

    // ============================================================
    // 8. Instanciacao do DUT
    // ============================================================

    minisoc_aes_top dut (
        // Clock e reset
        .clk_i              (clk_i),
        .rst_n_i            (rst_n_i),

        // Interface de configuracao
        .start_i            (start_i),
        .cfg_key_i          (cfg_key_i),
        .cfg_iv_i           (cfg_iv_i),
        .cfg_counter_i      (cfg_counter_i),
        .cfg_num_blocks_i   (cfg_num_blocks_i),
        .cfg_mode_i         (cfg_mode_i),
        .cfg_decrypt_i      (cfg_decrypt_i),

        // Interface de status
        .busy_o             (busy_o),
        .done_o             (done_o),
        .error_o            (error_o),
        .blocks_done_o      (blocks_done_o),

        // Interface com a memoria
        .mem_addr_o         (mem_addr_o),
        .mem_wdata_o        (mem_wdata_o),
        .mem_wr_en_o        (mem_wr_en_o),
        .mem_rdata_i        (mem_rdata_i)
    );

    // ============================================================
    // 9. Instanciacao da memoria compartilhada
    // ============================================================

    minisoc_memory u_memory (
        // Controle de ownership
        .mem_sel_aes_i      (mem_sel_aes_i),

        // Interface externa - Testbench
        .mem_clk_i          (clk_i),
        .ext_addr_i         (ext_addr_i),
        .ext_wdata_i        (ext_wdata_i),
        .ext_wr_en_i        (ext_wr_en_i),
        .ext_rdata_o        (ext_rdata_o),

        // Interface interna - AES Engine
        .sys_clk_i          (clk_i),
        .aes_addr_i         (mem_addr_o),
        .aes_wdata_i        (mem_wdata_o),
        .aes_wr_en_i        (mem_wr_en_o),
        .aes_rdata_o        (mem_rdata_i)
    );

    // ============================================================
    // 10. Geracao de clock
    // ============================================================

    initial begin
        clk_i = 1'b0;

        forever begin
            #(CLK_PERIOD / 2.0);
            clk_i = ~clk_i;
        end
    end

    // ============================================================
    // 11. Inicializacao dos sinais e reset
    // ============================================================

    task automatic initialize_signals();
        // Reset e controle
        rst_n_i          = 1'b0;
        start_i          = 1'b0;

        // Configuracao do AES Engine
        cfg_key_i        = '0;
        cfg_iv_i         = '0;
        cfg_counter_i    = '0;
        cfg_num_blocks_i = '0;
        cfg_mode_i       = MODE_ECB;
        cfg_decrypt_i    = 1'b0;

        // Ownership da memoria
        mem_sel_aes_i    = 1'b0;

        // Interface externa
        ext_addr_i       = '0;
        ext_wdata_i      = '0;
        ext_wr_en_i      = 1'b0;
    endtask

    task automatic reset_dut();
        // Ativa o reset em nivel baixo
        rst_n_i     = 1'b0;

        // Garante ausencia de novas operacoes
        start_i     = 1'b0;
        ext_wr_en_i = 1'b0;

        // Mantem o reset ativo por cinco ciclos
        repeat (5) begin
            @(negedge clk_i);
        end

        // Libera o reset
        rst_n_i = 1'b1;

        // Aguarda a estabilizacao do controlador
        repeat (2) begin
            @(negedge clk_i);
        end
    endtask

    // ============================================================
    // 12. Funcoes auxiliares de verificacao
    // ============================================================

    task automatic check_condition(
        input logic  condition,
        input string description
    );
        total_checks++;

        if (condition === 1'b1) begin
            passed_checks++;
        end else begin
            failed_checks++;

            $display(
                "[FAIL] %s | Time: %0t",
                description,
                $time
            );
        end
    endtask

    task automatic check_word(
        input logic [31:0] actual,
        input logic [31:0] expected,
        input int          address,
        input string       case_name
    );
        total_checks++;

        if (!$isunknown(actual) &&
            !$isunknown(expected) &&
            (actual === expected)) begin
            passed_checks++;
        end else begin
            failed_checks++;

            $display(
                "[FAIL] %s | Address: %0d | Expected: %08h | Actual: %08h",
                case_name,
                address,
                expected,
                actual
            );
        end
    endtask

    // ============================================================
    // 13. Controle e acesso a memoria
    // ============================================================

    task automatic set_memory_owner(
        input logic select_aes
    );
        // Realiza a troca durante o nivel baixo do clock
        @(negedge clk_i);

        // Garante que o AES Engine esteja ocioso
        if (busy_o !== 1'b0) begin
            $fatal(
                1,
                "[ERROR] Cannot change memory owner while AES is busy"
            );
        end

        // Desabilita a escrita externa
        ext_wr_en_i   = 1'b0;

        // Seleciona o proprietario
        mem_sel_aes_i = select_aes;
    endtask

    task automatic write_memory_word(
        input logic [9:0]  address,
        input logic [31:0] data
    );
        // Verifica o proprietario da memoria
        if (mem_sel_aes_i !== 1'b0) begin
            $fatal(
                1,
                "[ERROR] External memory write without ownership"
            );
        end

        // Configura os sinais na borda de descida
        @(negedge clk_i);

        ext_addr_i  = address;
        ext_wdata_i = data;
        ext_wr_en_i = 1'b1;

        // A escrita ocorre na proxima borda de subida
        @(posedge clk_i);

        // Desabilita a escrita na borda de descida
        @(negedge clk_i);

        ext_wr_en_i = 1'b0;
    endtask

    task automatic read_memory_word(
        input  logic [9:0]  address,
        output logic [31:0] data
    );
        // Verifica o proprietario da memoria
        if (mem_sel_aes_i !== 1'b0) begin
            $fatal(
                1,
                "[ERROR] External memory read without ownership"
            );
        end

        // Configura a leitura na borda de descida
        @(negedge clk_i);

        ext_addr_i  = address;
        ext_wr_en_i = 1'b0;

        // A memoria atualiza a saida na borda de subida
        @(posedge clk_i);

        // Captura o resultado apos a estabilizacao
        @(negedge clk_i);

        data = ext_rdata_o;
    endtask

    // ============================================================
    // 14. Inicializacao da operacao
    // ============================================================

    task automatic start_operation();
        // Verifica se o AES possui o controle da memoria
        if (mem_sel_aes_i !== 1'b1) begin
            $fatal(
                1,
                "[ERROR] AES start without memory ownership"
            );
        end

        // Ativa START na borda de descida
        @(negedge clk_i);

        // Garante que o AES esteja ocioso
        if (busy_o !== 1'b0) begin
            $fatal(
                1,
                "[ERROR] Cannot start AES while busy"
            );
        end

        start_i = 1'b1;

        // O DUT captura START na borda de subida
        @(posedge clk_i);

        // Desativa START na borda de descida
        @(negedge clk_i);

        start_i = 1'b0;
    endtask

    // ============================================================
    // 15. Verificacao de configuracoes invalidas
    // ============================================================

    task automatic test_invalid_configuration(
        input string case_name,
        input logic [31:0] test_num_blocks,
        input logic [2:0] test_mode
    );
        int failures_before;
        int case_failures;

        // 1. Inicializacao do cenario
        total_control_cases++;
        failures_before = failed_checks;
        $display("");
        $display("================================================");
        $display("CONTROL TEST: %s", case_name);
        $display("================================================");

        // 2. Reset do AES Engine
        reset_dut();

        // 3. Configuracao dos parametros
        @(negedge clk_i);
        cfg_key_i        = REF_KEY;
        cfg_iv_i         = 128'h000102030405060708090A0B0C0D0E0F;
        cfg_counter_i    = 64'd0;
        cfg_num_blocks_i = test_num_blocks;
        cfg_mode_i       = test_mode;
        cfg_decrypt_i    = 1'b0;
        $display("[CONFIG] %s | Mode: %03b | Blocks: %0d",
                 case_name, cfg_mode_i, cfg_num_blocks_i);

        // 4. Entrega da memoria e envio de START
        set_memory_owner(1'b1);
        start_operation();

        // 5. Verificacao da rejeicao (51 amostras)
        for (int cycle = 0; cycle <= 50; cycle++) begin
            check_condition(busy_o == 1'b0,
                $sformatf("%s | BUSY remains inactive | Cycle: %0d", case_name, cycle));
            check_condition(done_o == 1'b0,
                $sformatf("%s | DONE remains inactive | Cycle: %0d", case_name, cycle));
            check_condition(error_o == 1'b1,
                $sformatf("%s | ERROR asserted | Cycle: %0d", case_name, cycle));
            check_condition(blocks_done_o == 9'd0,
                $sformatf("%s | No blocks processed | Cycle: %0d", case_name, cycle));
            check_condition(mem_wr_en_o == 1'b0,
                $sformatf("%s | No memory write | Cycle: %0d", case_name, cycle));
            if (cycle < 50) begin
                @(negedge clk_i);
            end
        end

        // 6. Contabilizacao dos resultados
        case_failures = failed_checks - failures_before;
        if (case_failures == 0) begin
            passed_control_cases++;
            $display("[CONTROL PASS] %s", case_name);
        end else begin
            failed_control_cases++;
            $display("[CONTROL FAIL] %s | Failures: %0d", case_name, case_failures);
        end

        // 7. Restauracao do ambiente
        reset_dut();
        set_memory_owner(1'b0);
    endtask

    // ============================================================
    // 16. Testes de quantidades invalidas de blocos
    // ============================================================

    task automatic test_invalid_block_counts();
        $display("");
        $display("================================================");
        $display("INVALID BLOCK COUNT TESTS");
        $display("================================================");
        test_invalid_configuration("INVALID_NUM_BLOCKS_0", 32'd0, MODE_ECB);
        test_invalid_configuration("INVALID_NUM_BLOCKS_257", 32'd257, MODE_ECB);
        test_invalid_configuration("INVALID_NUM_BLOCKS_513", 32'd513, MODE_ECB);
    endtask

    // ============================================================
    // 17. Testes de modos nao suportados
    // ============================================================

    task automatic test_unsupported_modes();
        $display("");
        $display("================================================");
        $display("UNSUPPORTED MODE TESTS");
        $display("================================================");
        test_invalid_configuration("UNSUPPORTED_MODE_PCBC", 32'd1, MODE_PCBC);
        test_invalid_configuration("UNSUPPORTED_MODE_CFB", 32'd1, MODE_CFB);
        test_invalid_configuration("UNSUPPORTED_MODE_OFB", 32'd1, MODE_OFB);
        test_invalid_configuration("RESERVED_MODE_6", 32'd1, MODE_RESERVED_6);
        test_invalid_configuration("RESERVED_MODE_7", 32'd1, MODE_RESERVED_7);
    endtask

    // ============================================================
    // 18. Tarefas auxiliares para operacoes validas
    // ============================================================

    task automatic prepare_ecb_reference();
        set_memory_owner(1'b0);
        write_memory_word(10'd0, REF_PLAINTEXT[127:96]);
        write_memory_word(10'd1, REF_PLAINTEXT[95:64]);
        write_memory_word(10'd2, REF_PLAINTEXT[63:32]);
        write_memory_word(10'd3, REF_PLAINTEXT[31:0]);

        @(negedge clk_i);
        cfg_key_i        = REF_KEY;
        cfg_iv_i         = 128'd0;
        cfg_counter_i    = 64'd0;
        cfg_num_blocks_i = 32'd1;
        cfg_mode_i       = MODE_ECB;
        cfg_decrypt_i    = 1'b0;
        set_memory_owner(1'b1);
    endtask

    task automatic wait_for_completion(
        input string case_name,
        input int expected_blocks
    );
        int cycles;
        int timeout_cycles;
        logic [8:0] previous_blocks_done;

        cycles = 0;
        previous_blocks_done = blocks_done_o;
        timeout_cycles = TIMEOUT_BASE + TIMEOUT_PER_BLOCK * expected_blocks;

        while ((done_o !== 1'b1) || (busy_o !== 1'b0)) begin
            if (cycles >= timeout_cycles) begin
                $fatal(1, "[TIMEOUT] %s | Cycles: %0d", case_name, cycles);
            end
            @(negedge clk_i);
            cycles++;

            check_condition(
                ((busy_o == 1'b1) && (done_o == 1'b0)) ||
                ((busy_o == 1'b0) && (done_o == 1'b1)),
                $sformatf("%s | BUSY/DONE consistency | Cycle: %0d", case_name, cycles));
            check_condition(error_o == 1'b0,
                $sformatf("%s | ERROR during operation | Cycle: %0d", case_name, cycles));
            check_condition(blocks_done_o <= expected_blocks,
                $sformatf("%s | BLOCKS_DONE within range | Cycle: %0d", case_name, cycles));
            check_condition(blocks_done_o >= previous_blocks_done,
                $sformatf("%s | BLOCKS_DONE monotonic | Cycle: %0d", case_name, cycles));
            check_condition({1'b0, blocks_done_o} <=
                ({1'b0, previous_blocks_done} + 10'd1),
                $sformatf("%s | BLOCKS_DONE increment | Cycle: %0d", case_name, cycles));
            previous_blocks_done = blocks_done_o;
        end

        // Verificacao do status final
        check_condition(busy_o == 1'b0, $sformatf("%s | Final BUSY", case_name));
        check_condition(done_o == 1'b1, $sformatf("%s | Final DONE", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | Final ERROR", case_name));
        check_condition(blocks_done_o == expected_blocks,
            $sformatf("%s | Final BLOCKS_DONE", case_name));
        $display("[COMPLETE] %s | Remaining cycles: %0d | Blocks: %0d",
                 case_name, cycles, blocks_done_o);
    endtask

    task automatic compare_ecb_reference(input string case_name);
        logic [31:0] actual_word;
        set_memory_owner(1'b0);
        read_memory_word(10'd0, actual_word);
        check_word(actual_word, REF_CIPHERTEXT[127:96], 0, case_name);
        read_memory_word(10'd1, actual_word);
        check_word(actual_word, REF_CIPHERTEXT[95:64], 1, case_name);
        read_memory_word(10'd2, actual_word);
        check_word(actual_word, REF_CIPHERTEXT[63:32], 2, case_name);
        read_memory_word(10'd3, actual_word);
        check_word(actual_word, REF_CIPHERTEXT[31:0], 3, case_name);
    endtask

    // ============================================================
    // 19. Teste de START durante BUSY
    // ============================================================

    task automatic test_start_while_busy();
        string case_name;
        int failures_before;
        int case_failures;
        int elapsed_cycles;

        case_name = "START_WHILE_BUSY";
        total_control_cases++;
        failures_before = failed_checks;
        $display("");
        $display("================================================");
        $display("CONTROL TEST: %s", case_name);
        $display("================================================");

        // 1. Reset e preparacao da operacao original
        reset_dut();
        prepare_ecb_reference();

        // 2. Envio do primeiro START
        start_operation();
        elapsed_cycles = 0;
        check_condition(busy_o == 1'b1, $sformatf("%s | First START accepted", case_name));
        check_condition(done_o == 1'b0, $sformatf("%s | DONE after first START", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | ERROR after first START", case_name));
        check_condition(blocks_done_o == 9'd0, $sformatf("%s | BLOCKS_DONE after first START", case_name));

        // 3. Aguarda o processamento
        repeat (20) begin
            @(negedge clk_i);
            elapsed_cycles++;
            check_condition(busy_o == 1'b1, $sformatf("%s | BUSY before second START", case_name));
            check_condition(done_o == 1'b0, $sformatf("%s | DONE before second START", case_name));
            check_condition(error_o == 1'b0, $sformatf("%s | ERROR before second START", case_name));
        end

        // 4. Envio intencional de START durante BUSY
        if (busy_o !== 1'b1) begin
            $fatal(1, "[ERROR] %s | AES not busy before second START", case_name);
        end
        $display("[INJECT] Second START while BUSY = 1");
        start_i = 1'b1;
        @(posedge clk_i);
        @(negedge clk_i);
        start_i = 1'b0;
        elapsed_cycles++;

        // 5. Verifica o comportamento apos o segundo START
        check_condition(busy_o == 1'b1, $sformatf("%s | BUSY after second START", case_name));
        check_condition(done_o == 1'b0, $sformatf("%s | DONE after second START", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | ERROR after second START", case_name));

        // 6. Aguarda a conclusao da operacao original
        while ((done_o !== 1'b1) || (busy_o !== 1'b0)) begin
            if (elapsed_cycles >= (TIMEOUT_BASE + TIMEOUT_PER_BLOCK)) begin
                $fatal(1, "[TIMEOUT] %s", case_name);
            end
            @(negedge clk_i);
            elapsed_cycles++;
            check_condition(error_o == 1'b0, $sformatf("%s | ERROR during processing", case_name));
            check_condition(
                ((busy_o == 1'b1) && (done_o == 1'b0)) ||
                ((busy_o == 1'b0) && (done_o == 1'b1)),
                $sformatf("%s | BUSY/DONE consistency", case_name));
        end

        // Latencia especifica da baseline atual
        check_condition(elapsed_cycles == BASELINE_ONE_BLOCK_CYCLES,
            $sformatf("%s | Original latency preserved | Cycles: %0d", case_name, elapsed_cycles));
        check_condition(blocks_done_o == 9'd1,
            $sformatf("%s | Exactly one block processed", case_name));
        $display("[LATENCY] %s | Cycles: %0d", case_name, elapsed_cycles);

        // 7. Verifica ausencia de uma nova operacao
        repeat (50) begin
            @(negedge clk_i);
            check_condition(busy_o == 1'b0, $sformatf("%s | No additional operation", case_name));
            check_condition(done_o == 1'b1, $sformatf("%s | DONE remains asserted", case_name));
            check_condition(error_o == 1'b0, $sformatf("%s | No unexpected ERROR", case_name));
            check_condition(blocks_done_o == 9'd1, $sformatf("%s | BLOCKS_DONE remains unchanged", case_name));
            check_condition(mem_wr_en_o == 1'b0, $sformatf("%s | No additional memory write", case_name));
        end

        // 8. Comparacao do resultado criptografico
        compare_ecb_reference(case_name);

        // 9. Contabilizacao dos resultados
        case_failures = failed_checks - failures_before;
        if (case_failures == 0) begin
            passed_control_cases++;
            $display("[CONTROL PASS] %s", case_name);
        end else begin
            failed_control_cases++;
            $display("[CONTROL FAIL] %s | Failures: %0d", case_name, case_failures);
        end

        // 10. Restauracao do ambiente
        reset_dut();
        set_memory_owner(1'b0);
    endtask

    // ============================================================
    // 20. Verificacao da captura da configuracao
    // ============================================================

    // Auxiliares de contabilizacao para os novos cenarios.
    task automatic begin_control_case(input string case_name,
                                      output int failures_before);
        total_control_cases++;
        failures_before = failed_checks;
        $display("");
        $display("================================================");
        $display("CONTROL TEST: %s", case_name);
        $display("================================================");
    endtask

    task automatic finish_control_case(input string case_name,
                                       input int failures_before);
        int case_failures;
        case_failures = failed_checks - failures_before;
        if (case_failures == 0) begin
            passed_control_cases++;
            $display("[CONTROL PASS] %s", case_name);
        end else begin
            failed_control_cases++;
            $display("[CONTROL FAIL] %s | Failures: %0d", case_name, case_failures);
        end
        reset_dut();
        set_memory_owner(1'b0);
    endtask

    task automatic check_vector_file(input string file_path);
        int fd;
        fd = $fopen(file_path, "r");
        if (fd == 0) begin
            $fatal(1, "[ERROR] Cannot open vector: %s", file_path);
        end
        $fclose(fd);
    endtask

    task automatic load_capture_vectors(input string vector_name);
        string case_path;
        case_path = $sformatf("tb/vectors/%s", vector_name);
        check_vector_file({case_path, "/config.hex"});
        check_vector_file({case_path, "/input.hex"});
        check_vector_file({case_path, "/expected.hex"});

        foreach (capture_config[i]) begin
            capture_config[i] = 'x;
        end
        foreach (capture_input[i]) begin
            capture_input[i] = 'x;
        end
        foreach (capture_expected[i]) begin
            capture_expected[i] = 'x;
        end

        $readmemh({case_path, "/config.hex"}, capture_config);
        $readmemh({case_path, "/input.hex"}, capture_input);
        $readmemh({case_path, "/expected.hex"}, capture_expected);

        foreach (capture_config[i]) begin
            if ($isunknown(capture_config[i])) begin
                $fatal(1, "[ERROR] Invalid capture config word: %0d", i);
            end
        end
        if (capture_config[12] != CAPTURE_TEST_BLOCKS) begin
            $fatal(1, "[ERROR] Invalid capture test block count");
        end
        if ((capture_config[11] != 32'd0) ||
            !((capture_config[10] == 32'd0) ||
              (capture_config[10] == 32'd1) ||
              (capture_config[10] == 32'd5))) begin
            $fatal(1, "[ERROR] Invalid mode/direction for capture test");
        end
        for (int i = 0; i < CAPTURE_TEST_WORDS; i++) begin
            if ($isunknown(capture_input[i]) || $isunknown(capture_expected[i])) begin
                $fatal(1, "[ERROR] Invalid capture vector word: %0d", i);
            end
        end
        $display("[LOAD] %s | Blocks: %0d | Words: %0d",
                 vector_name, CAPTURE_TEST_BLOCKS, CAPTURE_TEST_WORDS);
    endtask

    task automatic prepare_capture_operation();
        set_memory_owner(1'b0);
        for (int i = 0; i < CAPTURE_TEST_WORDS; i++) begin
            write_memory_word(i[9:0], capture_input[i]);
        end
        @(negedge clk_i);
        cfg_key_i = {capture_config[0], capture_config[1],
                     capture_config[2], capture_config[3]};
        cfg_iv_i = {capture_config[4], capture_config[5],
                    capture_config[6], capture_config[7]};
        cfg_counter_i = {capture_config[8], capture_config[9]};
        cfg_mode_i       = capture_config[10][2:0];
        cfg_decrypt_i    = capture_config[11][0];
        cfg_num_blocks_i = capture_config[12];
        set_memory_owner(1'b1);
    endtask

    task automatic modify_configuration_while_busy(input logic [2:0] new_mode);
        if (busy_o !== 1'b1) begin
            $fatal(1, "[ERROR] AES not busy during configuration change");
        end
        cfg_key_i        = ~cfg_key_i;
        cfg_iv_i         = ~cfg_iv_i;
        cfg_counter_i    = ~cfg_counter_i;
        cfg_mode_i       = new_mode;
        cfg_decrypt_i    = ~cfg_decrypt_i;
        cfg_num_blocks_i = 32'd1;
        $display("[INJECT] Configuration changed during BUSY");
        $display("         New mode: %03b | Decrypt: %0d | Blocks: %0d",
                 cfg_mode_i, cfg_decrypt_i, cfg_num_blocks_i);
    endtask

    task automatic compare_capture_results(input string case_name);
        logic [31:0] actual_word;
        int failures_before;
        failures_before = failed_checks;
        set_memory_owner(1'b0);
        for (int i = 0; i < CAPTURE_TEST_WORDS; i++) begin
            read_memory_word(i[9:0], actual_word);
            check_word(actual_word, capture_expected[i], i, case_name);
        end
        if (failed_checks == failures_before) begin
            $display("[MEMORY PASS] %s | Words: %0d/%0d", case_name,
                     CAPTURE_TEST_WORDS, CAPTURE_TEST_WORDS);
        end
    endtask

    task automatic test_configuration_capture(input string case_name,
                                              input string vector_name,
                                              input logic [2:0] new_mode);
        int failures_before;
        begin_control_case(case_name, failures_before);
        reset_dut();
        load_capture_vectors(vector_name);
        prepare_capture_operation();
        start_operation();
        check_status_after_valid_start(case_name);

        // START ja foi capturado; altera entradas antes da proxima subida.
        modify_configuration_while_busy(new_mode);
        @(negedge clk_i);
        check_condition(busy_o == 1'b1, $sformatf("%s | BUSY after config change", case_name));
        check_condition(done_o == 1'b0, $sformatf("%s | DONE after config change", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | ERROR after config change", case_name));
        wait_for_completion(case_name, CAPTURE_TEST_BLOCKS);
        compare_capture_results(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_configuration_changes();
        $display("\nCONFIGURATION CAPTURE TESTS");
        test_configuration_capture("CONFIG_CAPTURE_ECB", "03_ecb_encrypt_002", MODE_CBC);
        test_configuration_capture("CONFIG_CAPTURE_CBC", "09_cbc_encrypt_002", MODE_CTR);
        test_configuration_capture("CONFIG_CAPTURE_CTR", "15_ctr_encrypt_002", MODE_ECB);
    endtask

    // ============================================================
    // 21. Verificacao da persistencia dos sinais de status
    // ============================================================

    task automatic check_idle_status(input string case_name,
                                     input logic expected_done,
                                     input logic expected_error,
                                     input logic [8:0] expected_blocks_done,
                                     input int observation_cycles);
        for (int cycle = 0; cycle <= observation_cycles; cycle++) begin
            check_condition(busy_o == 1'b0,
                $sformatf("%s | Idle BUSY | Cycle: %0d", case_name, cycle));
            check_condition(done_o == expected_done,
                $sformatf("%s | Sticky DONE | Cycle: %0d", case_name, cycle));
            check_condition(error_o == expected_error,
                $sformatf("%s | Sticky ERROR | Cycle: %0d", case_name, cycle));
            check_condition(blocks_done_o == expected_blocks_done,
                $sformatf("%s | Stable BLOCKS_DONE | Cycle: %0d", case_name, cycle));
            check_condition(mem_wr_en_o == 1'b0,
                $sformatf("%s | No memory write | Cycle: %0d", case_name, cycle));
            if (cycle < observation_cycles) begin
                @(negedge clk_i);
            end
        end
    endtask

    task automatic check_status_after_valid_start(input string case_name);
        check_condition(busy_o == 1'b1, $sformatf("%s | Valid START accepted", case_name));
        check_condition(done_o == 1'b0, $sformatf("%s | DONE cleared", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | ERROR cleared", case_name));
        check_condition(blocks_done_o == 9'd0, $sformatf("%s | BLOCKS_DONE cleared", case_name));
    endtask

    task automatic test_sticky_done();
        string case_name;
        int failures_before;
        case_name = "STICKY_DONE";
        begin_control_case(case_name, failures_before);
        reset_dut();
        prepare_ecb_reference();
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        check_idle_status(case_name, 1'b1, 1'b0, 9'd1, OBSERVATION_CYCLES);
        // Nova operacao sem reset intermediario.
        prepare_ecb_reference();
        check_idle_status(case_name, 1'b1, 1'b0, 9'd1, 0);
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_sticky_error();
        string case_name;
        int failures_before;
        case_name = "STICKY_ERROR";
        begin_control_case(case_name, failures_before);
        reset_dut();
        prepare_ecb_reference();
        @(negedge clk_i);
        cfg_num_blocks_i = 32'd0;
        start_operation();
        check_idle_status(case_name, 1'b0, 1'b1, 9'd0, OBSERVATION_CYCLES);
        // Corrigir a configuracao nao limpa ERROR sem START valido.
        prepare_ecb_reference();
        check_idle_status(case_name, 1'b0, 1'b1, 9'd0, 0);
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_sticky_done_error();
        string case_name;
        int failures_before;
        case_name = "STICKY_DONE_ERROR";
        begin_control_case(case_name, failures_before);
        reset_dut();
        prepare_ecb_reference();
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        check_idle_status(case_name, 1'b1, 1'b0, 9'd1, 0);
        @(negedge clk_i);
        cfg_num_blocks_i = 32'd0;
        set_memory_owner(1'b1);
        start_operation();
        check_idle_status(case_name, 1'b1, 1'b1, 9'd1, OBSERVATION_CYCLES);
        compare_ecb_reference(case_name);
        prepare_ecb_reference();
        check_idle_status(case_name, 1'b1, 1'b1, 9'd1, 0);
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_sticky_flags();
        $display("\nSTICKY STATUS FLAG TESTS");
        test_sticky_done();
        test_sticky_error();
        test_sticky_done_error();
    endtask

    // ============================================================
    // 22. Verificacao da integridade da memoria
    // ============================================================

    task automatic fill_memory_pattern();
        logic [31:0] pattern_word;
        set_memory_owner(1'b0);
        for (int i = 0; i < MEMORY_WORDS; i++) begin
            pattern_word = MEMORY_PATTERN ^ i;
            write_memory_word(i[9:0], pattern_word);
        end
        $display("[MEMORY FILL] Words: %0d", MEMORY_WORDS);
    endtask

    task automatic monitor_memory_writes(input string case_name,
                                         input int expected_blocks);
        int expected_words, written_words, cycles, timeout_cycles;
        expected_words = expected_blocks * WORDS_PER_BLOCK;
        written_words = 0;
        cycles = 0;
        timeout_cycles = TIMEOUT_BASE + TIMEOUT_PER_BLOCK * expected_blocks;
        while ((done_o !== 1'b1) || (busy_o !== 1'b0)) begin
            if (cycles >= timeout_cycles) begin
                $fatal(1, "[TIMEOUT] %s", case_name);
            end
            // Amostra a transacao antes das atualizacoes NBA do DUT.
            @(posedge clk_i);
            check_condition(!$isunknown(mem_wr_en_o),
                $sformatf("%s | Valid write enable", case_name));
            if (mem_wr_en_o === 1'b1) begin
                check_condition(mem_addr_o < expected_words,
                    $sformatf("%s | Write address within range: %0d", case_name, mem_addr_o));
                check_condition(mem_addr_o == written_words,
                    $sformatf("%s | Sequential write address: %0d", case_name, mem_addr_o));
                written_words++;
            end
            @(negedge clk_i);
            cycles++;
            check_condition(error_o == 1'b0, $sformatf("%s | ERROR during processing", case_name));
        end
        check_condition(written_words == expected_words,
            $sformatf("%s | Exact number of memory writes", case_name));
        check_condition(busy_o == 1'b0, $sformatf("%s | Final BUSY", case_name));
        check_condition(done_o == 1'b1, $sformatf("%s | Final DONE", case_name));
        check_condition(error_o == 1'b0, $sformatf("%s | Final ERROR", case_name));
        check_condition(blocks_done_o == expected_blocks,
            $sformatf("%s | Final BLOCKS_DONE", case_name));
        $display("[MEMORY WRITES] %s | Actual: %0d | Expected: %0d",
                 case_name, written_words, expected_words);
    endtask

    task automatic check_preserved_memory(input string case_name,
                                          input int processed_words);
        logic [31:0] actual_word, expected_word;
        int failures_before, preserved_words;
        failures_before = failed_checks;
        preserved_words = MEMORY_WORDS - processed_words;
        if ((processed_words < 0) || (processed_words > MEMORY_WORDS)) begin
            $fatal(1, "[ERROR] Invalid preserved-memory range");
        end
        set_memory_owner(1'b0);
        for (int i = processed_words; i < MEMORY_WORDS; i++) begin
            expected_word = MEMORY_PATTERN ^ i;
            read_memory_word(i[9:0], actual_word);
            check_word(actual_word, expected_word, i, case_name);
        end
        if (failed_checks == failures_before) begin
            $display("[MEMORY PRESERVED] %s | Words: %0d/%0d",
                     case_name, preserved_words, preserved_words);
        end else begin
            $display("[MEMORY CORRUPTION] %s | Errors: %0d", case_name,
                     failed_checks - failures_before);
        end
    endtask

    task automatic test_memory_integrity_one_block();
        string case_name;
        int failures_before;
        case_name = "MEMORY_INTEGRITY_1_BLOCK";
        begin_control_case(case_name, failures_before);
        reset_dut();
        fill_memory_pattern();
        prepare_ecb_reference();
        start_operation();
        check_status_after_valid_start(case_name);
        monitor_memory_writes(case_name, 1);
        compare_ecb_reference(case_name);
        check_preserved_memory(case_name, WORDS_PER_BLOCK);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_memory_integrity_two_blocks();
        string case_name;
        int failures_before;
        case_name = "MEMORY_INTEGRITY_2_BLOCKS";
        begin_control_case(case_name, failures_before);
        reset_dut();
        fill_memory_pattern();
        load_capture_vectors("09_cbc_encrypt_002");
        prepare_capture_operation();
        start_operation();
        check_status_after_valid_start(case_name);
        monitor_memory_writes(case_name, CAPTURE_TEST_BLOCKS);
        compare_capture_results(case_name);
        check_preserved_memory(case_name, CAPTURE_TEST_WORDS);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_memory_integrity();
        $display("\nMEMORY INTEGRITY TESTS");
        test_memory_integrity_one_block();
        test_memory_integrity_two_blocks();
    endtask

    // ============================================================
    // 23. Reset durante processamento e limpeza de status
    // ============================================================

    // Chamado a partir da borda de descida. Com periodo de 10 ns,
    // afirma reset 1 ns depois e verifica 1 ns apos a afirmacao,
    // antes da proxima borda de subida (5 ns apos a descida).
    task automatic apply_checked_reset(input string case_name);
        #1;
        start_i = 1'b0;
        ext_wr_en_i = 1'b0;
        rst_n_i = 1'b0;
        #1;
        check_condition(clk_i == 1'b0,
            $sformatf("%s | Asynchronous reset sampled before posedge", case_name));
        check_idle_status(case_name, 1'b0, 1'b0, 9'd0, 0);
        $display("[RESET] %s | Asynchronous reset asserted", case_name);

        // Mantem ownership do AES durante reset e observacao.
        repeat (5) begin
            @(negedge clk_i);
            check_idle_status(case_name, 1'b0, 1'b0, 9'd0, 0);
        end
        rst_n_i = 1'b1;
        check_idle_status(case_name, 1'b0, 1'b0, 9'd0, OBSERVATION_CYCLES);
        $display("[RESET RELEASE] %s | Idle status verified", case_name);
    endtask

    // Espera um ponto observavel sem depender do nome dos estados internos.
    // before_write=1: primeira escrita anunciada, ainda nao efetuada.
    // before_write=0: primeiro bloco completamente escrito e contabilizado.
    task automatic wait_for_reset_point(input string case_name,
                                        input logic before_write);
        int cycles, writes_seen;
        cycles = 0;
        writes_seen = 0;
        while (1) begin
            if ((busy_o !== 1'b1) || (done_o !== 1'b0) ||
                (error_o !== 1'b0)) begin
                $fatal(1, "[ERROR] %s | Operation not active at reset point", case_name);
            end
            if (before_write && (mem_wr_en_o === 1'b1)) begin
                check_condition(mem_addr_o == 10'd0,
                    $sformatf("%s | First pending write address", case_name));
                check_condition(blocks_done_o == 9'd0,
                    $sformatf("%s | No completed blocks before reset", case_name));
                break;
            end
            if (!before_write && (blocks_done_o === 9'd1)) begin
                check_condition(mem_wr_en_o == 1'b0,
                    $sformatf("%s | No pending write at block boundary", case_name));
                break;
            end
            if (cycles >= TIMEOUT_BASE + TIMEOUT_PER_BLOCK * CAPTURE_TEST_BLOCKS) begin
                $fatal(1, "[TIMEOUT] %s | Reset point not reached", case_name);
            end
            @(posedge clk_i);
            check_condition(!$isunknown(mem_wr_en_o),
                $sformatf("%s | Known write enable before reset", case_name));
            if (mem_wr_en_o === 1'b1) begin
                check_condition(mem_addr_o == writes_seen,
                    $sformatf("%s | Write address before reset", case_name));
                writes_seen++;
            end
            @(negedge clk_i);
            cycles++;
        end
        check_condition(writes_seen == (before_write ? 0 : WORDS_PER_BLOCK),
            $sformatf("%s | Exact writes before reset: %0d", case_name, writes_seen));
        $display("[INJECT] %s | Completed blocks: %0d | Writes: %0d",
                 case_name, blocks_done_o, writes_seen);
    endtask

    // Verifica toda a memoria ANTES de carregar o novo vetor de recuperacao.
    task automatic compare_interrupted_memory(input string case_name,
                                               input int completed_blocks);
        logic [31:0] actual_word, expected_word;
        int failures_before;
        failures_before = failed_checks;
        set_memory_owner(1'b0);
        for (int i = 0; i < MEMORY_WORDS; i++) begin
            if (i < completed_blocks * WORDS_PER_BLOCK) begin
                expected_word = capture_expected[i];
            end else if (i < CAPTURE_TEST_WORDS) begin
                expected_word = capture_input[i];
            end else begin
                expected_word = MEMORY_PATTERN ^ i;
            end
            read_memory_word(i[9:0], actual_word);
            check_word(actual_word, expected_word, i, case_name);
        end
        if (failed_checks == failures_before) begin
            $display("[RESET MEMORY PASS] %s | Words: %0d/%0d",
                     case_name, MEMORY_WORDS, MEMORY_WORDS);
        end
    endtask

    // Recuperacao com nova chave: AES-128 ECB, chave e plaintext zero.
    // Referencia conhecida: 66e94bd4ef8a2c3b884cfa59ca342b2e.
    task automatic verify_recovery_after_reset(input string case_name);
        logic [127:0] expected_ciphertext;
        logic [31:0] actual_word;
        expected_ciphertext = 128'h66E94BD4EF8A2C3B884CFA59CA342B2E;
        set_memory_owner(1'b0);
        for (int i = 0; i < WORDS_PER_BLOCK; i++) begin
            write_memory_word(i[9:0], 32'd0);
        end
        @(negedge clk_i);
        cfg_key_i        = 128'd0;
        cfg_iv_i         = 128'd0;
        cfg_counter_i    = 64'd0;
        cfg_mode_i       = MODE_ECB;
        cfg_decrypt_i    = 1'b0;
        cfg_num_blocks_i = 32'd1;
        set_memory_owner(1'b1);
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        set_memory_owner(1'b0);
        for (int i = 0; i < WORDS_PER_BLOCK; i++) begin
            read_memory_word(i[9:0], actual_word);
            check_word(actual_word, expected_ciphertext[127-i*32 -: 32], i, case_name);
        end
        $display("[RECOVERY CHECKED] %s | New key and plaintext", case_name);
    endtask

    task automatic test_reset_during_processing(input string case_name,
                                                input logic before_write);
        int failures_before;
        begin_control_case(case_name, failures_before);
        reset_dut();
        fill_memory_pattern();
        load_capture_vectors("09_cbc_encrypt_002");
        prepare_capture_operation();
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_reset_point(case_name, before_write);
        apply_checked_reset(case_name);
        compare_interrupted_memory(case_name, before_write ? 0 : 1);
        verify_recovery_after_reset(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_reset_sticky_flags();
        string case_name;
        int failures_before;
        case_name = "RESET_STICKY_FLAGS";
        begin_control_case(case_name, failures_before);
        reset_dut();
        prepare_ecb_reference();
        start_operation();
        check_status_after_valid_start(case_name);
        wait_for_completion(case_name, 1);
        compare_ecb_reference(case_name);
        // Ativa ERROR mantendo DONE e BLOCKS_DONE da operacao anterior.
        @(negedge clk_i);
        cfg_num_blocks_i = 32'd0;
        set_memory_owner(1'b1);
        start_operation();
        check_idle_status(case_name, 1'b1, 1'b1, 9'd1, 0);
        apply_checked_reset(case_name);
        // O reset do AES nao apaga o resultado ja armazenado.
        compare_ecb_reference(case_name);
        verify_recovery_after_reset(case_name);
        finish_control_case(case_name, failures_before);
    endtask

    task automatic test_reset_behavior();
        $display("\nRESET BEHAVIOR TESTS");
        test_reset_during_processing("RESET_BEFORE_WRITE", 1'b1);
        test_reset_during_processing("RESET_AFTER_FIRST_BLOCK", 1'b0);
        test_reset_sticky_flags();
    endtask

    // ============================================================
    // 24. Automatizacao dos cenarios de controle
    // ============================================================

    task automatic run_all_control_tests();
        test_invalid_block_counts();
        test_unsupported_modes();
        test_start_while_busy();
        test_configuration_changes();
        test_sticky_flags();
        test_memory_integrity();
        test_reset_behavior();
    endtask

    // ============================================================
    // 25. Resumo geral da verificacao
    // ============================================================

    function automatic logic all_tests_passed();
        return (total_control_cases == TOTAL_CONTROL_CASES) &&
               (passed_control_cases == TOTAL_CONTROL_CASES) &&
               (failed_control_cases == 0) &&
               (total_checks > 0) &&
               (passed_checks == total_checks) && (failed_checks == 0);
    endfunction

    task automatic print_summary();
        $display("");
        $display("================================================");
        $display("AES ENGINE CONTROL VERIFICATION SUMMARY");
        $display("================================================");
        $display("Expected control cases: %0d", TOTAL_CONTROL_CASES);
        $display("Total control cases   : %0d", total_control_cases);
        $display("Passed control cases  : %0d", passed_control_cases);
        $display("Failed control cases  : %0d", failed_control_cases);
        $display("Total checks          : %0d", total_checks);
        $display("Passed checks         : %0d", passed_checks);
        $display("Failed checks         : %0d", failed_checks);
        if (all_tests_passed()) begin
            $display("AES ENGINE CONTROL VERIFICATION: PASS");
        end else begin
            $display("AES ENGINE CONTROL VERIFICATION: FAIL");
        end
        $display("================================================");
    endtask

    // ============================================================
    // 26. Execucao principal
    // ============================================================

    initial begin
        $display("MINISOC AES ENGINE - WEEK 6 CONTROL TESTBENCH");
        initialize_signals();
        reset_dut();
        run_all_control_tests();
        print_summary();
        if (!all_tests_passed()) begin
            $fatal(1, "[ERROR] AES Engine control verification failed");
        end
        $finish;
    end

    // Protecao global: 1 ms de tempo simulado, acima do tempo previsto.
    initial begin
        #1000000;
        $fatal(1, "[TIMEOUT] Global control testbench watchdog");
    end

endmodule
