/*
 * Projeto: MiniSoC AES
 * Modulo: minisoc_mem_ownership
 * Semana 7 - Integracao do MiniSoC.
 *
 * Adaptador de ownership da memoria single-port.
 * Captura externa por toggle e bundled-data, drenagem,
 * selecao de clock e concessao explicita ao AES.
 *
 * Contrato de integracao:
 * - clk_i sempre ativo; mem_clk_i <= 200 MHz, clk_i = 2 GHz.
 * - Mestre externo aguarda inicializacao e concessao e encerra
 *   seus acessos antes de solicitar a troca de ownership.
 * - mem_sel_aes_i e produzido no dominio clk_i.
 * - Top-level impede devolucao durante processamento e mantem
 *   sys_clk_i ativo ate a confirmacao da devolucao.
 * - SRAM nao possui reset. CDC, gating e mux de clock requerem
 *   analise estrutural e restricoes de temporizacao fisica.
 */
module minisoc_mem_ownership (
    input  logic        clk_i,
    input  logic        rst_n_i,
    input  logic        mem_sel_aes_i,
    output logic        aes_grant_o,
    output logic        ext_grant_o,
    output logic        ownership_busy_o,
    input  logic        mem_clk_i,
    input  logic [9:0]  ext_addr_i,
    input  logic [31:0] ext_wdata_i,
    input  logic        ext_wr_en_i,
    output logic [31:0] ext_rdata_o,
    input  logic        sys_clk_i,
    input  logic [9:0]  aes_addr_i,
    input  logic [31:0] aes_wdata_i,
    input  logic        aes_wr_en_i,
    output logic [31:0] aes_rdata_o
);

    // =====================================================
    // 1. CONSTANTES
    // =====================================================
    localparam int ADDR_WIDTH = 10;
    localparam int DATA_WIDTH = 32;
    localparam int EXT_REQ_WIDTH = ADDR_WIDTH + DATA_WIDTH + 1;
    localparam int EXT_DRAIN_CYCLES = 4;

    // 2. ESTADOS DO CONTROLE DE OWNERSHIP
    typedef enum logic [1:0] {
        ST_EXTERNAL, ST_TO_AES, ST_AES, ST_TO_EXTERNAL
    } owner_state_t;
    owner_state_t state_q;

    // 3. SINAIS DE RESET
    logic [1:0] ref_rst_sync_q, ext_rst_sync_q, aes_rst_sync_q;
    logic ref_rst_n, ext_rst_n, aes_rst_n;

    // 4. CAPTURA DA SOLICITACAO EXTERNA
    logic [EXT_REQ_WIDTH-1:0] ext_req_hold_q;
    logic ext_req_toggle_q;

    // 5. CDC DA SOLICITACAO EXTERNA
    logic ext_req_meta_q, ext_req_sync_q, ext_req_seen_q;
    logic ext_req_arrived;

    // 6. INTERFACE EXTERNA INTERNA DA MEMORIA
    logic [ADDR_WIDTH-1:0] ram_ext_addr_q;
    logic [DATA_WIDTH-1:0] ram_ext_wdata_q;
    logic ram_ext_wr_en_q;
    logic ext_issue_q, ram_ext_clk, ext_clk_enable_q;
    logic ext_accept, ext_pending;

    // 7. CONTROLE DE DRENAGEM
    logic [$clog2(EXT_DRAIN_CYCLES + 1)-1:0] drain_count_q;
    logic drain_complete;

    // 8. CONTROLE DA SELECAO DE CLOCK
    logic route_aes_req, route_aes_q;
    logic route_aes_meta_q, route_aes_sync_q;
    logic [1:0] route_req_sync_q;

    // 9. CONCESSAO DE ACESSO AO AES
    logic [1:0] aes_grant_sync_q;
    logic aes_grant_meta_q, aes_grant_ref_q;

    // =====================================================
    // 10. SINCRONIZACAO DOS RESETS
    // =====================================================
    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) ref_rst_sync_q <= 2'b00;
        else          ref_rst_sync_q <= {ref_rst_sync_q[0], 1'b1};
    end

    always_ff @(posedge mem_clk_i or negedge rst_n_i) begin
        if (!rst_n_i) ext_rst_sync_q <= 2'b00;
        else          ext_rst_sync_q <= {ext_rst_sync_q[0], 1'b1};
    end

    always_ff @(posedge sys_clk_i or negedge rst_n_i) begin
        if (!rst_n_i) aes_rst_sync_q <= 2'b00;
        else          aes_rst_sync_q <= {aes_rst_sync_q[0], 1'b1};
    end

    assign ref_rst_n = ref_rst_sync_q[1];
    assign ext_rst_n = ext_rst_sync_q[1];
    assign aes_rst_n = aes_rst_sync_q[1];

    // 11. CAPTURA DA SOLICITACAO EXTERNA
    always_ff @(posedge mem_clk_i or negedge ext_rst_n) begin
        if (!ext_rst_n) begin
            ext_req_hold_q   <= '0;
            ext_req_toggle_q <= 1'b0;
        end else begin
            ext_req_hold_q   <= {ext_addr_i, ext_wdata_i, ext_wr_en_i};
            ext_req_toggle_q <= ~ext_req_toggle_q;
        end
    end

    // 12. SINCRONIZACAO DA SOLICITACAO EXTERNA
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            ext_req_meta_q <= 1'b0;
            ext_req_sync_q <= 1'b0;
        end else begin
            ext_req_meta_q <= ext_req_toggle_q;
            ext_req_sync_q <= ext_req_meta_q;
        end
    end

    // 13. DETECCAO DE NOVA SOLICITACAO
    assign ext_req_arrived = ref_rst_n &&
                             (ext_req_sync_q != ext_req_seen_q);

    // 14. REGISTRO DO TOGGLE OBSERVADO
    // Acompanha o toggle inclusive quando o acesso nao e autorizado.
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) ext_req_seen_q <= 1'b0;
        else if (ext_req_arrived) ext_req_seen_q <= ext_req_sync_q;
    end

    // =====================================================
    // 15. AUTORIZACAO DOS ACESSOS EXTERNOS
    // =====================================================
    assign ext_accept = ref_rst_n && !route_aes_sync_q &&
                        !aes_grant_ref_q &&
                        ((state_q == ST_EXTERNAL) ||
                         (state_q == ST_TO_AES));

    // 16. PREPARACAO DOS ACESSOS EXTERNOS
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            ram_ext_addr_q  <= '0;
            ram_ext_wdata_q <= '0;
            ram_ext_wr_en_q <= 1'b0;
            ext_issue_q     <= 1'b0;
        end else begin
            ext_issue_q <= 1'b0;
            if (ext_req_arrived && ext_accept) begin
                ram_ext_addr_q  <= ext_req_hold_q[42:33];
                ram_ext_wdata_q <= ext_req_hold_q[32:1];
                ram_ext_wr_en_q <= ext_req_hold_q[0];
                ext_issue_q     <= 1'b1;
            end
        end
    end

    // 17. IDENTIFICACAO DE ACESSO PENDENTE
    assign ext_pending = ext_req_arrived || ext_issue_q;

    // 18. CLOCK INTERNO DE ACESSO EXTERNO
    // Habilitacao muda apenas na fase baixa do clock invertido.
    // Sem reset assincrono direto no latch de gating.
    always_latch begin
        if (clk_i) begin
            ext_clk_enable_q <= ref_rst_n && ext_issue_q && !route_aes_q;
        end
    end
    assign ram_ext_clk = ~clk_i & ext_clk_enable_q;

    // =====================================================
    // 19. CONTROLE DE DRENAGEM DOS ACESSOS EXTERNOS
    // =====================================================
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            drain_count_q <= '0;
        end else begin
            if ((state_q != ST_TO_AES) && (state_q != ST_TO_EXTERNAL))
                drain_count_q <= '0;
            else if (ext_pending)
                drain_count_q <= '0;
            else if (!drain_complete)
                drain_count_q <= drain_count_q + 1'b1;
        end
    end
    assign drain_complete = (drain_count_q == EXT_DRAIN_CYCLES);

    // 20. MAQUINA DE ESTADOS DE OWNERSHIP
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            state_q <= ST_TO_EXTERNAL;
        end else begin
            case (state_q)
                ST_EXTERNAL: begin
                    if (mem_sel_aes_i) state_q <= ST_TO_AES;
                end
                ST_TO_AES: begin
                    if (!mem_sel_aes_i) state_q <= ST_EXTERNAL;
                    else if (drain_complete && !ext_pending)
                        state_q <= ST_AES;
                end
                ST_AES: begin
                    // Completa a concessao antes de solicitar devolucao.
                    if (!mem_sel_aes_i && route_aes_sync_q && aes_grant_ref_q)
                        state_q <= ST_TO_EXTERNAL;
                end
                ST_TO_EXTERNAL: begin
                    if (!route_aes_sync_q && !aes_grant_ref_q &&
                        drain_complete && !ext_pending)
                        state_q <= ST_EXTERNAL;
                end
                default: state_q <= ST_TO_EXTERNAL;
            endcase
        end
    end

    // 21. SOLICITACAO DE SELECAO DO CAMINHO AES
    assign route_aes_req = ref_rst_n && (state_q == ST_AES);

    // =====================================================
    // 22. SINCRONIZACAO DA SOLICITACAO DE ROTA
    // =====================================================
    always_ff @(posedge sys_clk_i or negedge aes_rst_n) begin
        if (!aes_rst_n) route_req_sync_q <= 2'b00;
        else route_req_sync_q <= {route_req_sync_q[0], route_aes_req};
    end

    // 23. SELECAO EFETIVA DO CAMINHO AES
    always_ff @(negedge sys_clk_i or negedge aes_rst_n) begin
        if (!aes_rst_n) route_aes_q <= 1'b0;
        else            route_aes_q <= route_req_sync_q[1];
    end

    // 24. CONFIRMACAO DA ROTA NO DOMINIO ALWAYS-ON
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            route_aes_meta_q <= 1'b0;
            route_aes_sync_q <= 1'b0;
        end else begin
            route_aes_meta_q <= route_aes_q;
            route_aes_sync_q <= route_aes_meta_q;
        end
    end

    // 25. CONCESSAO DE ACESSO AO AES ENGINE
    always_ff @(posedge sys_clk_i or negedge aes_rst_n) begin
        if (!aes_rst_n) aes_grant_sync_q <= 2'b00;
        else aes_grant_sync_q <= {
            aes_grant_sync_q[0], route_aes_q && route_req_sync_q[1]
        };
    end
    assign aes_grant_o = aes_rst_n && aes_grant_sync_q[1] &&
                         route_req_sync_q[1] && route_aes_q;

    // 26. CONFIRMACAO DA CONCESSAO AO AES
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            aes_grant_meta_q <= 1'b0;
            aes_grant_ref_q  <= 1'b0;
        end else begin
            aes_grant_meta_q <= aes_grant_o;
            aes_grant_ref_q  <= aes_grant_meta_q;
        end
    end

    // 27. INDICACOES DE OWNERSHIP
    assign ext_grant_o = ref_rst_n && (state_q == ST_EXTERNAL) &&
                         !route_aes_sync_q && !aes_grant_ref_q;

    assign ownership_busy_o = !ref_rst_n || !(
        ((state_q == ST_EXTERNAL) && !mem_sel_aes_i && ext_grant_o) ||
        ((state_q == ST_AES) && mem_sel_aes_i &&
         route_aes_sync_q && aes_grant_ref_q)
    );

    // =====================================================
    // 28. INSTANCIACAO DA MEMORIA SINGLE-PORT
    // =====================================================
    minisoc_memory u_memory (
        .mem_sel_aes_i (route_aes_q),
        .mem_clk_i     (ram_ext_clk),
        .ext_addr_i    (ram_ext_addr_q),
        .ext_wdata_i   (ram_ext_wdata_q),
        .ext_wr_en_i   (ram_ext_wr_en_q),
        .ext_rdata_o   (ext_rdata_o),
        .sys_clk_i     (sys_clk_i),
        .aes_addr_i    (aes_addr_i),
        .aes_wdata_i   (aes_wdata_i),
        .aes_wr_en_i   (aes_wr_en_i && aes_grant_o),
        .aes_rdata_o   (aes_rdata_o)
    );
endmodule
