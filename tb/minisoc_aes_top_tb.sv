`timescale 1ns/1ps

// ============================================================================
// MiniSoC AES - Semana 6
// Testbench integrado do AES Engine.
//
// Verificacao funcional dos modos ECB, CBC e CTR.
// Operacoes de cifragem e decriptacao com 1, 2 e 256 blocos.
// Comparacao com vetores gerados pelo Golden Model Python.
// ============================================================================

module minisoc_aes_top_tb;

    // ============================================================
    // 1. Constantes do testbench
    // ============================================================

    localparam int MEMORY_WORDS      = 1024;
    localparam int WORDS_PER_BLOCK   = 4;
    localparam int MAX_BLOCKS        = 256;

    localparam int CONFIG_WORDS      = 18;
    localparam int TOTAL_TEST_CASES  = 18;

    localparam real CLK_PERIOD       = 10.0;

    // Limites de seguranca para a simulacao
    localparam int TIMEOUT_BASE      = 100;
    localparam int TIMEOUT_PER_BLOCK = 100;

    // ============================================================
    // 2. Clock e reset
    // ============================================================

    logic clk_i;
    logic rst_n_i;

    // ============================================================
    // 3. Interface de configuracao
    // ============================================================

    logic         start_i;

    logic [127:0] cfg_key_i;
    logic [127:0] cfg_iv_i;
    logic [63:0]  cfg_counter_i;

    logic [31:0]  cfg_num_blocks_i;
    logic [2:0]   cfg_mode_i;
    logic         cfg_decrypt_i;

    // ============================================================
    // 4. Interface de status
    // ============================================================

    logic         busy_o;
    logic         done_o;
    logic         error_o;

    logic [8:0]   blocks_done_o;

    // ============================================================
    // 5. Interface com a memoria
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

    // Contadores de verificacao
    int           total_checks  = 0;
    int           passed_checks = 0;
    int           failed_checks = 0;

    // Contadores de cenarios
    int           total_cases   = 0;
    int           passed_cases  = 0;
    int           failed_cases  = 0;

    // Arrays para armazenamento dos vetores
    logic [31:0]  config_words   [0:CONFIG_WORDS-1];
    logic [31:0]  input_words    [0:MEMORY_WORDS-1];
    logic [31:0]  expected_words [0:MEMORY_WORDS-1];

    // Quantidade de palavras do cenario atual
    int           num_words;

    // ============================================================
    // 6. Instanciacao do DUT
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
    // 7. Instanciacao da memoria compartilhada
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
    // 8. Geracao de clock
    // ============================================================

    initial begin
        clk_i = 1'b0;

        forever begin
            #(CLK_PERIOD / 2.0);
            clk_i = ~clk_i;
        end
    end

    // ============================================================
    // 9. Inicializacao dos sinais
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
        cfg_mode_i       = 3'b000;
        cfg_decrypt_i    = 1'b0;

        // Ownership da memoria
        mem_sel_aes_i    = 1'b0;

        // Interface externa
        ext_addr_i       = '0;
        ext_wdata_i      = '0;
        ext_wr_en_i      = 1'b0;
    endtask

    // ============================================================
    // 10. Reset do AES Engine
    // ============================================================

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
    // 11. Funcoes auxiliares de verificacao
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
    // 12. Leitura dos vetores de verificacao
    // ============================================================

    task automatic check_file(
        input string file_path
    );
        int file_handle;

        file_handle = $fopen(file_path, "r");

        if (file_handle == 0) begin
            $fatal(
                1,
                "[ERROR] Cannot open file: %s",
                file_path
            );
        end

        $fclose(file_handle);
    endtask

    task automatic load_vectors(
        input string case_name
    );
        string case_path;
        string config_path;
        string input_path;
        string expected_path;

        // --------------------------------------------------------
        // 1. Construcao dos caminhos
        // --------------------------------------------------------

        case_path     = $sformatf("tb/vectors/%s", case_name);
        config_path   = {case_path, "/config.hex"};
        input_path    = {case_path, "/input.hex"};
        expected_path = {case_path, "/expected.hex"};

        // --------------------------------------------------------
        // 2. Verificacao dos arquivos
        // --------------------------------------------------------

        check_file(config_path);
        check_file(input_path);
        check_file(expected_path);

        // --------------------------------------------------------
        // 3. Limpeza dos arrays
        // --------------------------------------------------------

        foreach (config_words[i]) begin
            config_words[i] = 'x;
        end

        foreach (input_words[i]) begin
            input_words[i] = 'x;
        end

        foreach (expected_words[i]) begin
            expected_words[i] = 'x;
        end

        // --------------------------------------------------------
        // 4. Leitura das configuracoes
        // --------------------------------------------------------

        $readmemh(
            config_path,
            config_words,
            0,
            CONFIG_WORDS - 1
        );

        foreach (config_words[i]) begin
            if ($isunknown(config_words[i])) begin
                $fatal(
                    1,
                    "[ERROR] Invalid config word %0d: %s",
                    i,
                    case_name
                );
            end
        end

        // --------------------------------------------------------
        // 5. Validacao da quantidade de blocos
        // --------------------------------------------------------

        if ((config_words[12] == 0) ||
            (config_words[12] > MAX_BLOCKS)) begin
            $fatal(
                1,
                "[ERROR] Invalid NUM_BLOCKS in vector: %s",
                case_name
            );
        end

        // --------------------------------------------------------
        // 6. Calculo da quantidade de palavras
        // --------------------------------------------------------

        num_words = config_words[12] * WORDS_PER_BLOCK;

        // --------------------------------------------------------
        // 7. Leitura dos dados de entrada e esperados
        // --------------------------------------------------------

        $readmemh(
            input_path,
            input_words,
            0,
            num_words - 1
        );

        $readmemh(
            expected_path,
            expected_words,
            0,
            num_words - 1
        );

        // --------------------------------------------------------
        // 8. Validacao dos dados carregados
        // --------------------------------------------------------

        for (int i = 0; i < num_words; i++) begin
            if ($isunknown(input_words[i]) ||
                $isunknown(expected_words[i])) begin
                $fatal(
                    1,
                    "[ERROR] Invalid vector word %0d: %s",
                    i,
                    case_name
                );
            end
        end

        // --------------------------------------------------------
        // 9. Informacoes do cenario carregado
        // --------------------------------------------------------

        $display(
            "[LOAD] %s | Blocks: %0d | Words: %0d",
            case_name,
            config_words[12],
            num_words
        );
    endtask

    // ============================================================
    // 13. Controle e carregamento da memoria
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

    task automatic load_memory(
        input string case_name
    );
        // Valida a quantidade de palavras
        if ((num_words <= 0) ||
            (num_words > MEMORY_WORDS)) begin
            $fatal(
                1,
                "[ERROR] Invalid memory load size: %0d",
                num_words
            );
        end

        // Entrega o controle da memoria ao testbench
        set_memory_owner(1'b0);

        // Carrega os dados de entrada
        for (int i = 0; i < num_words; i++) begin
            write_memory_word(
                i[9:0],
                input_words[i]
            );
        end

        // Garante que a escrita esteja desabilitada
        ext_wr_en_i = 1'b0;

        $display(
            "[MEMORY LOAD] %s | Words: %0d",
            case_name,
            num_words
        );
    endtask

    // ============================================================
    // 14. Configuracao e inicializacao do AES Engine
    // ============================================================

    task automatic configure_aes();
        // Configura os sinais na borda de descida
        @(negedge clk_i);

        // Garante que o AES Engine esteja ocioso
        if (busy_o !== 1'b0) begin
            $fatal(
                1,
                "[ERROR] Cannot configure AES while busy"
            );
        end

        // Reconstrucao da chave de 128 bits
        cfg_key_i = {
            config_words[0],
            config_words[1],
            config_words[2],
            config_words[3]
        };

        // Reconstrucao do IV de 128 bits
        cfg_iv_i = {
            config_words[4],
            config_words[5],
            config_words[6],
            config_words[7]
        };

        // Reconstrucao do contador de 64 bits
        cfg_counter_i = {
            config_words[8],
            config_words[9]
        };

        // Configuracao do modo de operacao
        cfg_mode_i       = config_words[10][2:0];

        // Configuracao da direcao
        cfg_decrypt_i    = config_words[11][0];

        // Quantidade de blocos
        cfg_num_blocks_i = config_words[12];

        // Garante que START permaneca desativado
        start_i          = 1'b0;
    endtask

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

    task automatic launch_operation(
        input string case_name
    );
        // Configura os parametros do AES Engine
        configure_aes();

        // Entrega o controle da memoria ao AES
        set_memory_owner(1'b1);

        // Inicia a operacao criptografica
        start_operation();

        // Informacoes da operacao iniciada
        $display(
            "[START] %s | Mode: %03b | Decrypt: %0d | Blocks: %0d",
            case_name,
            cfg_mode_i,
            cfg_decrypt_i,
            cfg_num_blocks_i
        );
    endtask

    // ============================================================
    // 15. Monitoramento da operacao e timeout
    // ============================================================

    task automatic check_operation_start(
        input string case_name
    );
        check_condition(
            busy_o == 1'b1,
            $sformatf("%s | BUSY after START", case_name)
        );

        check_condition(
            done_o == 1'b0,
            $sformatf("%s | DONE cleared after START", case_name)
        );

        check_condition(
            error_o == 1'b0,
            $sformatf("%s | ERROR after START", case_name)
        );

        check_condition(
            blocks_done_o == 9'd0,
            $sformatf("%s | BLOCKS_DONE after START", case_name)
        );
    endtask

    task automatic wait_for_completion(
        input string case_name
    );
        int         cycles;
        int         timeout_cycles;
        logic [8:0] previous_blocks_done;

        // --------------------------------------------------------
        // 1. Inicializacao do monitoramento
        // --------------------------------------------------------

        cycles               = 0;
        previous_blocks_done = blocks_done_o;
        timeout_cycles       = TIMEOUT_BASE + (TIMEOUT_PER_BLOCK * config_words[12]);

        // --------------------------------------------------------
        // 2. Monitoramento da operacao
        // --------------------------------------------------------

        while ((done_o !== 1'b1) ||
               (busy_o !== 1'b0)) begin

            // Verifica o limite de ciclos
            if (cycles >= timeout_cycles) begin
                $fatal(
                    1,
                    "[TIMEOUT] %s | Cycles: %0d | BUSY: %b | DONE: %b | ERROR: %b | BLOCKS_DONE: %0d",
                    case_name,
                    cycles,
                    busy_o,
                    done_o,
                    error_o,
                    blocks_done_o
                );
            end

            // Aguarda o proximo ciclo
            @(negedge clk_i);

            cycles++;

            // ----------------------------------------------------
            // 3. Verificacao dos sinais de status
            // ----------------------------------------------------

            // 3.1. Verifica a consistencia entre BUSY e DONE
            check_condition(
                ((busy_o == 1'b1) && (done_o == 1'b0)) ||
                ((busy_o == 1'b0) && (done_o == 1'b1)),
                $sformatf(
                    "%s | BUSY/DONE consistency | Cycle: %0d",
                    case_name,
                    cycles
                )
            );

            // 3.2. Verifica a ausencia de erros durante a operacao
            check_condition(
                error_o == 1'b0,
                $sformatf(
                    "%s | ERROR during operation | Cycle: %0d",
                    case_name,
                    cycles
                )
            );

            // 3.3. Verifica o limite de blocos processados
            check_condition(
                blocks_done_o <= config_words[12],
                $sformatf(
                    "%s | BLOCKS_DONE within range | Cycle: %0d",
                    case_name,
                    cycles
                )
            );

            // 3.4. Verifica se o contador nao retrocede
            check_condition(
                blocks_done_o >= previous_blocks_done,
                $sformatf(
                    "%s | BLOCKS_DONE monotonic | Cycle: %0d",
                    case_name,
                    cycles
                )
            );

            // 3.5. Verifica o incremento maximo por ciclo
            check_condition(
                {1'b0, blocks_done_o} <= ({1'b0, previous_blocks_done} + 10'd1),
                $sformatf(
                    "%s | BLOCKS_DONE increment | Cycle: %0d",
                    case_name,
                    cycles
                )
            );

            // ----------------------------------------------------
            // 4. Atualizacao do contador anterior
            // ----------------------------------------------------

            previous_blocks_done = blocks_done_o;
        end

        // --------------------------------------------------------
        // 5. Informacoes da operacao concluida
        // --------------------------------------------------------

        $display(
            "[COMPLETE] %s | Cycles: %0d | Blocks: %0d",
            case_name,
            cycles,
            blocks_done_o
        );
    endtask

    task automatic check_final_status(
        input string case_name
    );
        // Verificacao do BUSY
        check_condition(
            busy_o == config_words[13][0],
            $sformatf("%s | Final BUSY", case_name)
        );

        // Verificacao do DONE
        check_condition(
            done_o == config_words[14][0],
            $sformatf("%s | Final DONE", case_name)
        );

        // Verificacao do ERROR
        check_condition(
            error_o == config_words[15][0],
            $sformatf("%s | Final ERROR", case_name)
        );

        // Verificacao da quantidade de blocos
        check_condition(
            blocks_done_o == config_words[16],
            $sformatf("%s | Final BLOCKS_DONE", case_name)
        );
    endtask

    // ============================================================
    // 16. Leitura e comparacao dos resultados
    // ============================================================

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

    task automatic compare_memory(
        input string case_name
    );
        logic [31:0] actual_word;
        int          failures_before;
        int          memory_failures;

        // --------------------------------------------------------
        // 1. Validacao da quantidade de palavras
        // --------------------------------------------------------

        if ((num_words <= 0) ||
            (num_words > MEMORY_WORDS)) begin
            $fatal(
                1,
                "[ERROR] Invalid memory comparison size: %0d",
                num_words
            );
        end

        // --------------------------------------------------------
        // 2. Recuperacao do controle da memoria
        // --------------------------------------------------------

        set_memory_owner(1'b0);

        // --------------------------------------------------------
        // 3. Registro das falhas anteriores
        // --------------------------------------------------------

        failures_before = failed_checks;

        // --------------------------------------------------------
        // 4. Leitura e comparacao dos resultados
        // --------------------------------------------------------

        for (int i = 0; i < num_words; i++) begin
            read_memory_word(
                i[9:0],
                actual_word
            );

            check_word(
                actual_word,
                expected_words[i],
                i,
                case_name
            );
        end

        // --------------------------------------------------------
        // 5. Calculo das falhas de comparacao
        // --------------------------------------------------------

        memory_failures = failed_checks - failures_before;

        // --------------------------------------------------------
        // 6. Resumo da comparacao
        // --------------------------------------------------------

        if (memory_failures == 0) begin
            $display(
                "[MEMORY PASS] %s | Words: %0d/%0d",
                case_name,
                num_words,
                num_words
            );
        end else begin
            $display(
                "[MEMORY FAIL] %s | Correct: %0d/%0d | Errors: %0d",
                case_name,
                num_words - memory_failures,
                num_words,
                memory_failures
            );
        end
    endtask

    // ============================================================
    // 17. Execucao individual dos cenarios
    // ============================================================

    task automatic run_test_case(
        input string case_name
    );
        int failures_before;
        int checks_before;
        int case_failures;
        int case_checks;

        // --------------------------------------------------------
        // 1. Inicializacao do cenario
        // --------------------------------------------------------

        total_cases++;

        failures_before = failed_checks;
        checks_before   = total_checks;

        $display("");
        $display("================================================");
        $display("TEST CASE %0d: %s", total_cases, case_name);
        $display("================================================");

        // --------------------------------------------------------
        // 2. Carregamento dos vetores
        // --------------------------------------------------------

        load_vectors(case_name);

        // Verifica a ordem dos cenarios no manifesto
        if (config_words[17] !== total_cases) begin
            $fatal(
                1,
                "[ERROR] Unexpected test ID: %s",
                case_name
            );
        end

        // --------------------------------------------------------
        // 3. Carregamento da memoria
        // --------------------------------------------------------

        load_memory(case_name);

        // --------------------------------------------------------
        // 4. Configuracao e inicio da operacao
        // --------------------------------------------------------

        launch_operation(case_name);

        // --------------------------------------------------------
        // 5. Monitoramento da operacao
        // --------------------------------------------------------

        check_operation_start(case_name);
        wait_for_completion(case_name);
        check_final_status(case_name);

        // --------------------------------------------------------
        // 6. Comparacao dos resultados
        // --------------------------------------------------------

        compare_memory(case_name);

        // --------------------------------------------------------
        // 7. Contabilizacao dos resultados
        // --------------------------------------------------------

        case_failures = failed_checks - failures_before;
        case_checks   = total_checks - checks_before;

        if (case_failures == 0) begin
            passed_cases++;

            $display(
                "[CASE PASS] %s | Checks: %0d",
                case_name,
                case_checks
            );
        end else begin
            failed_cases++;

            $display(
                "[CASE FAIL] %s | Checks: %0d | Failures: %0d",
                case_name,
                case_checks,
                case_failures
            );
        end
    endtask

    // ============================================================
    // 18. Execucao automatizada dos cenarios
    // ============================================================

    task automatic run_all_tests();
        int    manifest_handle;
        int    scan_result;
        int    manifest_cases;
        string manifest_path;
        string case_name;

        // --------------------------------------------------------
        // 1. Inicializacao
        // --------------------------------------------------------

        manifest_path  = "tb/vectors/manifest.txt";
        manifest_cases = 0;

        // --------------------------------------------------------
        // 2. Abertura do manifesto
        // --------------------------------------------------------

        manifest_handle = $fopen(manifest_path, "r");

        if (manifest_handle == 0) begin
            $fatal(
                1,
                "[ERROR] Cannot open manifest: %s",
                manifest_path
            );
        end

        // --------------------------------------------------------
        // 3. Leitura e execucao dos cenarios
        // --------------------------------------------------------

        scan_result = $fscanf(
            manifest_handle,
            "%s",
            case_name
        );

        while (scan_result == 1) begin
            manifest_cases++;

            if (manifest_cases > TOTAL_TEST_CASES) begin
                $fatal(
                    1,
                    "[ERROR] Too many test cases in manifest"
                );
            end

            run_test_case(case_name);

            scan_result = $fscanf(
                manifest_handle,
                "%s",
                case_name
            );
        end

        // --------------------------------------------------------
        // 4. Verificacao do termino da leitura
        // --------------------------------------------------------

        if (!$feof(manifest_handle)) begin
            $fatal(
                1,
                "[ERROR] Failed to read manifest"
            );
        end

        $fclose(manifest_handle);

        // --------------------------------------------------------
        // 5. Validacao da quantidade de cenarios
        // --------------------------------------------------------

        if (manifest_cases != TOTAL_TEST_CASES) begin
            $fatal(
                1,
                "[ERROR] Expected %0d test cases, found %0d",
                TOTAL_TEST_CASES,
                manifest_cases
            );
        end
    endtask

    // ============================================================
    // 19. Resumo geral da verificacao
    // ============================================================

    task automatic print_summary();
        $display("");
        $display("================================================");
        $display("     MINISOC AES - VERIFICATION SUMMARY");
        $display("================================================");

        $display("Total test cases : %0d", total_cases);
        $display("Passed cases     : %0d", passed_cases);
        $display("Failed cases     : %0d", failed_cases);

        $display("------------------------------------------------");

        $display("Total checks     : %0d", total_checks);
        $display("Passed checks    : %0d", passed_checks);
        $display("Failed checks    : %0d", failed_checks);

        $display("================================================");

        // Validacao do resultado geral
        if ((total_cases == TOTAL_TEST_CASES) &&
            (passed_cases == TOTAL_TEST_CASES) &&
            (failed_cases == 0) &&
            (total_checks > 0) &&
            (passed_checks == total_checks) &&
            (failed_checks == 0)) begin
            $display("AES ENGINE VERIFICATION: PASS");
        end else begin
            $display("AES ENGINE VERIFICATION: FAIL");
        end

        $display("================================================");
    endtask

    // ============================================================
    // 20. Execucao principal do testbench
    // ============================================================

    initial begin
        $display("");
        $display("================================================");
        $display("      MINISOC AES - SEMANA 6");
        $display("      AES ENGINE INTEGRATED TESTBENCH");
        $display("================================================");

        // --------------------------------------------------------
        // 1. Inicializacao dos sinais
        // --------------------------------------------------------

        initialize_signals();

        // --------------------------------------------------------
        // 2. Reset inicial do AES Engine
        // --------------------------------------------------------

        reset_dut();

        // --------------------------------------------------------
        // 3. Execucao dos cenarios criptograficos
        // --------------------------------------------------------

        run_all_tests();

        // --------------------------------------------------------
        // 4. Resumo geral
        // --------------------------------------------------------

        print_summary();

        // --------------------------------------------------------
        // 5. Encerramento da simulacao
        // --------------------------------------------------------

        if ((total_cases != TOTAL_TEST_CASES) ||
            (passed_cases != TOTAL_TEST_CASES) ||
            (failed_cases != 0) ||
            (total_checks == 0) ||
            (passed_checks != total_checks) ||
            (failed_checks != 0)) begin
            $fatal(
                1,
                "[ERROR] AES Engine verification failed"
            );
        end

        $finish;
    end

endmodule