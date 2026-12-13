/*
 * MiniSoC AES - Semana 7 - RTL v1.0 (candidato).
 * Interfaces externas: Block Guide v1.0.0, secao 3.
 * Integracao dos modulos SPI, PLL, AES, CDCs, reset e ownership.
 *
 * Contrato:
 * - Uma operacao pendente por vez. START exige os pedidos
 *   PLL_ENABLE=1 e MEM_SEL_AES=1. Pode aguardar lock/ownership.
 * - START adicional enquanto pendente, ou sem esses pedidos, e ignorado.
 * - MEM_SEL_AES e independente de PLL_ENABLE. Se o PLL ja estiver
 *   ativo, ele permanece ligado ate a devolucao da memoria.
 * - SYSTEM_CONTROL conserva o readback original do SPI (solicitacao).
 *   Nao exige leitura adicional de registrador no fluxo de 14 passos.
 * - Mestre externo encerra acessos antes da troca; a latencia de
 *   devolucao deve ser validada no fluxo externo, sem grants internos.
 * - Requer a interface revisada do ownership (sys_clk_available_i).
 * - A interface externa usa o adaptador AON (latencia adicional);
 *   a divergencia literal da secao 7.2 requer aceite do verificador.
 * - O PLL mock nao perde lock espontaneamente; perda inesperada
 *   durante uma operacao nao possui protocolo de recuperacao nesta RTL.
 * - PCBC, CFB e OFB ficam para a Semana 10.
 */
module minisoc_top (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        spi_sclk,
    input  logic        spi_cs_n,
    input  logic        spi_mosi,
    output logic        spi_miso,
    input  logic        mem_clk,
    input  logic [31:0] mem_i_data,
    input  logic        mem_i_wr_en,
    input  logic [9:0]  mem_i_addr,
    output logic [31:0] mem_o_data
);

    // =====================================================
    // 1. CONSTANTES E SINAIS INTERNOS
    // =====================================================
    localparam int CMD_WIDTH = 356;
    localparam int RESET_RELEASE_CYCLES = 4;

    logic sys_clk, pll_locked, rst_sys_n, sys_ready;
    logic ref_rst_n, sys_link_rst_n;
    (* ASYNC_REG = "TRUE" *) logic [1:0] ref_reset_q, sys_link_reset_q;

    // Solicitacoes SPI e controles efetivos (always-on).
    logic pll_enable_req, mem_sel_req;
    logic pll_enable_eff, mem_sel_eff;
    logic [1:0] pll_div_sel;
    logic spi_start;
    logic [127:0] cfg_key, cfg_iv;
    logic [63:0] cfg_counter;
    logic [31:0] cfg_num_blocks;
    logic [2:0] cfg_mode;
    logic cfg_decrypt;

    // Ownership: ext_grant e ownership_busy em clk;
    // aes_grant em sys_clk.
    logic ext_grant, aes_grant, ownership_busy;

    // CDC de comando.
    logic [CMD_WIDTH-1:0] cmd_payload, aes_payload;
    logic cmd_accept, cmd_src_ready, cmd_dst_ready, aes_start;
    logic [127:0] aes_key, aes_iv;
    logic [63:0] aes_counter;
    logic [31:0] aes_num_blocks;
    logic [2:0] aes_mode;
    logic aes_decrypt;

    // AES Engine.
    logic aes_busy, aes_done, aes_error;
    logic [8:0] aes_blocks_done;
    logic [9:0] aes_addr;
    logic [31:0] aes_wdata, aes_rdata;
    logic aes_wr_en;

    // CDC de status (snapshot bruto no dominio always-on).
    logic status_busy, status_done, status_error;
    logic [8:0] status_blocks_done;
    logic status_epoch, status_update, status_idle;
    logic aes_epoch_q;

    // Controle de operacao no dominio always-on.
    logic cmd_pending_q, expected_epoch_q;
    logic dispatch_epoch_q;
    logic terminal_seen_q, status_active_seen_q;
    logic cfg_supported, accepted_cfg_valid_q;
    logic done_visible_q, error_visible_q;
    logic [8:0] blocks_visible_q;
    logic matching_status, terminal_status;
    logic operation_complete;

    // Cruzamentos adicionais de controle.
    (* ASYNC_REG = "TRUE" *) logic [1:0] dispatch_epoch_sync_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] status_idle_sync_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] sys_ready_sync_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] pll_locked_sync_q;

    // =====================================================
    // 2. RESETS GLOBAIS LOCAIS (NAO DEPENDEM DO LOCK)
    // =====================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) ref_reset_q <= '0;
        else        ref_reset_q <= {ref_reset_q[0], 1'b1};
    end
    assign ref_rst_n = ref_reset_q[1];

    // Reset do epoch e da autorizacao de dispatch no dominio AES.
    // Preserva os identificadores durante um desligamento normal do PLL.
    always_ff @(posedge sys_clk or negedge rst_n) begin
        if (!rst_n) sys_link_reset_q <= '0;
        else        sys_link_reset_q <= {sys_link_reset_q[0], 1'b1};
    end
    assign sys_link_rst_n = sys_link_reset_q[1];

    // =====================================================
    // 3. CONTROLE EFETIVO DO PLL E DA MEMORIA
    // =====================================================
    always_ff @(posedge clk or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            pll_enable_eff <= 1'b0;
            mem_sel_eff    <= 1'b0;
        end else begin
            // Reserva a memoria durante todo o comando, inclusive ACK.
            // A solicitacao de ownership e independente do PLL.
            // Se o PLL ainda nao iniciou, o owner reserva a memoria
            // e aguarda lock antes de enviar a requisicao de rota.
            mem_sel_eff <= cmd_pending_q || cmd_accept || mem_sel_req;

            // Nao liga o PLL apenas pela inicializacao do ownership.
            // Se ja ligado, mantem clock ate retorno externo confirmado.
            // Inclui a solicitacao atual: evita perder clock quando uma
            // escrita simultanea solicita AES e desabilita o PLL.
            pll_enable_eff <= pll_enable_req || cmd_pending_q || cmd_accept ||
                              (pll_enable_eff &&
                               (mem_sel_req || mem_sel_eff ||
                                !ext_grant || ownership_busy));
        end
    end

    // =====================================================
    // 4. PLL E RESET OPERACIONAL DO AES
    // =====================================================
    minisoc_pll_mock u_pll (
        .clk_i         (clk),
        .rst_n_i       (ref_rst_n),
        .pll_enable_i  (pll_enable_eff),
        .pll_div_sel_i (pll_div_sel),
        .sys_clk_o     (sys_clk),
        .pll_locked_o  (pll_locked)
    );

    minisoc_reset_ctrl #(
        .RESET_RELEASE_CYCLES(RESET_RELEASE_CYCLES)
    ) u_reset_ctrl (
        .sys_clk_i    (sys_clk),
        .rst_n_i      (rst_n),
        .pll_locked_i (pll_locked),
        .rst_sys_n_o  (rst_sys_n),
        .sys_ready_o  (sys_ready)
    );

    // =====================================================
    // 5. SINCRONIZACAO DOS SINAIS DE RETORNO
    // =====================================================
    always_ff @(posedge clk or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            status_idle_sync_q <= '0;
            sys_ready_sync_q   <= '0;
            pll_locked_sync_q  <= '0;
        end else begin
            status_idle_sync_q <= {status_idle_sync_q[0], status_idle};
            sys_ready_sync_q   <= {sys_ready_sync_q[0], sys_ready};
            pll_locked_sync_q  <= {pll_locked_sync_q[0], pll_locked};
        end
    end

    // =====================================================
    // 6. SPI E REGISTRADORES VISIVEIS AO SOFTWARE
    // =====================================================
    minisoc_spi u_spi (
        .clk_i             (clk),
        .rst_n_i           (ref_rst_n),
        .spi_sclk_i        (spi_sclk),
        .spi_cs_n_i        (spi_cs_n),
        .spi_mosi_i        (spi_mosi),
        .spi_miso_o        (spi_miso),
        .cfg_key_o         (cfg_key),
        .cfg_iv_o          (cfg_iv),
        .cfg_counter_o     (cfg_counter),
        .cfg_num_blocks_o  (cfg_num_blocks),
        .cfg_mode_o        (cfg_mode),
        .cfg_decrypt_o     (cfg_decrypt),
        .aes_start_o       (spi_start),
        .aes_busy_i        (cmd_pending_q),
        .aes_done_i        (done_visible_q),
        .aes_error_i       (error_visible_q),
        .aes_blocks_done_i (blocks_visible_q),
        .mem_sel_aes_o     (mem_sel_req),
        .pll_enable_o      (pll_enable_req),
        .pll_div_sel_o     (pll_div_sel),
        .pll_locked_i      (pll_locked_sync_q[1])
    );

    // =====================================================
    // 7. ACEITACAO E TRANSPORTE DO COMANDO
    // =====================================================
    assign cmd_payload = {cfg_key, cfg_iv, cfg_counter,
                          cfg_num_blocks, cfg_mode, cfg_decrypt};

    assign cmd_accept = ref_rst_n && spi_start && cmd_src_ready &&
                        !cmd_pending_q && pll_enable_req && mem_sel_req;

    minisoc_cdc_cmd #(.DATA_WIDTH(CMD_WIDTH)) u_cdc_cmd (
        .src_clk_i   (clk),
        .dst_clk_i   (sys_clk),
        .rst_n_i     (rst_n),
        .src_start_i (cmd_accept),
        .src_data_i  (cmd_payload),
        .src_ready_o (cmd_src_ready),
        .dst_ready_i (cmd_dst_ready),
        .dst_start_o (aes_start),
        .dst_data_o  (aes_payload)
    );

    assign {aes_key, aes_iv, aes_counter, aes_num_blocks,
            aes_mode, aes_decrypt} = aes_payload;

    // =====================================================
    // 8. AUTORIZACAO DE EXECUCAO E EPOCH
    // =====================================================
    // O token de dispatch so avanca para o epoch do novo comando
    // depois que o ownership efetivo foi confirmado em clk.
    // Um grant antigo nao autoriza um comando novo durante devolucao.
    always_ff @(posedge sys_clk or negedge sys_link_rst_n) begin
        if (!sys_link_rst_n) begin
            dispatch_epoch_sync_q <= '0;
            aes_epoch_q           <= 1'b0;
        end else begin
            dispatch_epoch_sync_q <= {dispatch_epoch_sync_q[0], dispatch_epoch_q};
            if (aes_start) aes_epoch_q <= ~aes_epoch_q;
        end
    end

    // Todos os sinais desta expressao pertencem a sys_clk.
    // Nao usar status_idle diretamente aqui: no CDC STATUS esse
    // sinal depende de aes_start, o que fecharia um loop combinacional.
    // A operacao anterior ja foi drenada antes de uma nova admissao.
    assign cmd_dst_ready = sys_link_rst_n && sys_ready && aes_grant &&
                           !aes_busy &&
                           (dispatch_epoch_sync_q[1] != aes_epoch_q);

    // =====================================================
    // 9. AES ENGINE (RESET OPERACIONAL)
    // =====================================================
    minisoc_aes_top u_aes (
        .clk_i            (sys_clk),
        .rst_n_i          (rst_sys_n),
        .start_i          (aes_start),
        .cfg_key_i        (aes_key),
        .cfg_iv_i         (aes_iv),
        .cfg_counter_i    (aes_counter),
        .cfg_num_blocks_i (aes_num_blocks),
        .cfg_mode_i       (aes_mode),
        .cfg_decrypt_i    (aes_decrypt),
        .busy_o           (aes_busy),
        .done_o           (aes_done),
        .error_o          (aes_error),
        .blocks_done_o    (aes_blocks_done),
        .mem_addr_o       (aes_addr),
        .mem_wdata_o      (aes_wdata),
        .mem_wr_en_o      (aes_wr_en),
        .mem_rdata_i      (aes_rdata)
    );

    // =====================================================
    // 10. CDC DE STATUS (RESET GLOBAL)
    // =====================================================
    minisoc_cdc_status u_cdc_status (
        .sys_clk_i         (sys_clk),
        .clk_i             (clk),
        .rst_n_i           (rst_n),
        .aes_busy_i        (aes_busy),
        .aes_done_i        (aes_done),
        .aes_error_i       (aes_error),
        .aes_blocks_done_i (aes_blocks_done),
        .aes_start_i       (aes_start),
        .aes_epoch_i       (aes_epoch_q),
        .spi_busy_o        (status_busy),
        .spi_done_o        (status_done),
        .spi_error_o       (status_error),
        .spi_blocks_done_o (status_blocks_done),
        .spi_epoch_o       (status_epoch),
        .status_update_o   (status_update),
        .status_idle_o     (status_idle)
    );

    // =====================================================
    // 11. POLITICA DE STATUS E CONCLUSAO DA OPERACAO
    // =====================================================
    // Classificacao local apenas para a politica de DONE sticky.
    // Deve acompanhar config_valid do AES Engine (RTL v1.0).
    // Nao bloqueia comandos invalidos: o AES ainda os valida e
    // retorna o ERROR terminal pelo CDC.
    assign cfg_supported = (cfg_num_blocks >= 32'd1) &&
                           (cfg_num_blocks <= 32'd256) &&
                           ((cfg_mode == 3'b000) ||
                            (cfg_mode == 3'b001) ||
                            (cfg_mode == 3'b101));

    assign matching_status = cmd_pending_q && status_update &&
                             (status_epoch == expected_epoch_q);
    assign terminal_status = !status_busy && (status_done || status_error);

    // Exige terminal da operacao corrente, atividade observada e
    // retorno do ACK de status; cmd_src_ready confirma ACK do comando.
    assign operation_complete = cmd_pending_q && terminal_seen_q &&
                                status_active_seen_q && status_idle_sync_q[1] &&
                                cmd_src_ready;


    always_ff @(posedge clk or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            cmd_pending_q        <= 1'b0;
            expected_epoch_q     <= 1'b0;
            dispatch_epoch_q     <= 1'b0;
            terminal_seen_q      <= 1'b0;
            status_active_seen_q <= 1'b0;
            accepted_cfg_valid_q <= 1'b0;
            done_visible_q       <= 1'b0;
            error_visible_q      <= 1'b0;
            blocks_visible_q     <= '0;
        end else begin
            if (cmd_accept) begin
                cmd_pending_q        <= 1'b1;
                expected_epoch_q     <= ~expected_epoch_q;
                terminal_seen_q      <= 1'b0;
                status_active_seen_q <= 1'b0;
                accepted_cfg_valid_q <= cfg_supported;

                // START valido limpa resultado anterior imediatamente
                // na admissao; invalido preserva DONE e BLOCKS_DONE.
                // ERROR local evita interpretar DONE antigo como sucesso.
                error_visible_q <= !cfg_supported;

                if (cfg_supported) begin
                    done_visible_q   <= 1'b0;
                    blocks_visible_q <= '0;
                end

            end else if (cmd_pending_q) begin

                // Nao usa aes_grant diretamente no dominio clk.
                if (mem_sel_eff && !ownership_busy && !ext_grant &&
                    sys_ready_sync_q[1])
                    dispatch_epoch_q <= expected_epoch_q;

                // A conclusao da operacao tem prioridade sobre
                // as atualizacoes intermediarias de status.
                if (operation_complete) begin
                    cmd_pending_q        <= 1'b0;
                    terminal_seen_q      <= 1'b0;
                    status_active_seen_q <= 1'b0;
                    error_visible_q      <= status_error;

                    // Publica resultado terminal para
                    // configuracoes validas.
                    if (accepted_cfg_valid_q) begin
                        done_visible_q   <= status_done && !status_error;
                        blocks_visible_q <= status_blocks_done;
                    end

                    // Configuracao invalida preserva o ultimo resultado,
                    // inclusive se o AES sofreu reset operacional.

                end else begin

                    // Registra atividade do transporte de status.
                    if (!status_idle_sync_q[1])
                        status_active_seen_q <= 1'b1;

                    // Processa apenas status da operacao corrente.
                    if (matching_status) begin
                        if (terminal_status) begin
                            terminal_seen_q <= 1'b1;
                        end else if (status_busy && accepted_cfg_valid_q) begin
                            blocks_visible_q <= status_blocks_done;
                        end
                    end
                end
            end
        end
    end

    // =====================================================
    // 12. OWNERSHIP E MEMORIA SINGLE-PORT (RESET GLOBAL)
    // =====================================================
    minisoc_mem_ownership u_mem_ownership (
        .clk_i            (clk),
        .rst_n_i          (rst_n),
        .mem_sel_aes_i    (mem_sel_eff),
        // Owner so solicita a rota AES se houver clock para o handshake.
        .sys_clk_available_i (pll_locked_sync_q[1]),
        .aes_grant_o      (aes_grant),
        .ext_grant_o      (ext_grant),
        .ownership_busy_o (ownership_busy),
        .mem_clk_i        (mem_clk),
        .ext_addr_i       (mem_i_addr),
        .ext_wdata_i      (mem_i_data),
        .ext_wr_en_i      (mem_i_wr_en),
        .ext_rdata_o      (mem_o_data),
        .sys_clk_i        (sys_clk),
        .aes_addr_i       (aes_addr),
        .aes_wdata_i      (aes_wdata),
        .aes_wr_en_i      (aes_wr_en),
        .aes_rdata_o      (aes_rdata)
    );
endmodule
