
/*
 * Projeto: MiniSoC AES
 * Modulo: minisoc_cdc_status
 *
 * Semana 7 - Integracao do MiniSoC.
 *
 * Responsavel pela transferencia das informacoes
 * de status do AES Engine para o dominio always-on.
 *
 * Estrategia:
 * - Deteccao automatica de alteracoes;
 * - Transferencia do estado mais recente;
 * - Acompanhamento da operacao;
 * - Publicacao obrigatoria do status terminal;
 * - Handshake baseado em toggle;
 * - Transferencia coerente por bundled-data;
 * - Reutilizacao do modulo minisoc_cdc_cmd;
 * - Identificacao da operacao por epoch.
 */

module minisoc_cdc_status (

    // Clocks e reset global.
    input  logic       sys_clk_i,
    input  logic       clk_i,
    input  logic       rst_n_i,

    // Interface de status do AES Engine.
    input  logic       aes_busy_i,
    input  logic       aes_done_i,
    input  logic       aes_error_i,
    input  logic [8:0] aes_blocks_done_i,

    // Inicio e identificador da operacao no dominio AES.
    input  logic       aes_start_i,
    input  logic       aes_epoch_i,

    // Interface de status no dominio always-on.
    output logic       spi_busy_o,
    output logic       spi_done_o,
    output logic       spi_error_o,
    output logic [8:0] spi_blocks_done_o,

    // Identificador da operacao no dominio always-on.
    output logic       spi_epoch_o,

    // Indicacao de entrega de uma atualizacao.
    output logic       status_update_o,

    // Indicacao de ausencia de operacao acompanhada
    // e de transferencias pendentes.
    output logic       status_idle_o

);


    // =====================================================
    // 1. CONSTANTES
    // =====================================================

    // Status do AES:
    // BUSY        = 1 bit
    // DONE        = 1 bit
    // ERROR       = 1 bit
    // BLOCKS_DONE = 9 bits
    // EPOCH       = 1 bit

    localparam int STATUS_WIDTH = 13;


    // =====================================================
    // 2. SINAIS INTERNOS
    // =====================================================

    // Sincronizacao da liberacao do reset.
    logic [1:0] src_rst_sync_q;
    logic [1:0] dst_rst_sync_q;

    // Resets internos.
    logic src_rst_n;
    logic dst_rst_n;

    // Barramento com o status atual do AES.
    logic [STATUS_WIDTH-1:0] status_current;

    // Ultimo status aceito pelo mecanismo CDC.
    logic [STATUS_WIDTH-1:0] status_last_sent_q;

    // Deteccao de alteracoes.
    logic status_changed;

    // Acompanhamento da operacao atual.
    logic tracking_q;

    // Identificacao de um status terminal.
    logic status_terminal;

    // Interface de origem do mecanismo CDC.
    logic status_tx_start;
    logic status_tx_ready;

    // Interface de destino do mecanismo CDC.
    logic status_rx_start;

    logic [STATUS_WIDTH-1:0] status_rx_data;

    // Ultimo status entregue ao dominio always-on.
    logic [STATUS_WIDTH-1:0] status_out_q;


    // =====================================================
    // 3. ORGANIZACAO DO BARRAMENTO DE STATUS
    // =====================================================

    assign status_current = {

        aes_epoch_i,
        aes_blocks_done_i,
        aes_error_i,
        aes_done_i,
        aes_busy_i

    };


    // =====================================================
    // 4. SINCRONIZACAO DO RESET
    // =====================================================

    // Reset da logica de origem (dominio AES).
    // Assercao assincrona e liberacao sincrona.

    always_ff @(posedge sys_clk_i or negedge rst_n_i) begin

        if (!rst_n_i) begin

            src_rst_sync_q <= 2'b00;

        end
        else begin

            src_rst_sync_q <= {src_rst_sync_q[0], 1'b1};

        end
    end


    // Reset da logica de destino (dominio always-on).
    // Assercao assincrona e liberacao sincrona.

    always_ff @(posedge clk_i or negedge rst_n_i) begin

        if (!rst_n_i) begin

            dst_rst_sync_q <= 2'b00;

        end
        else begin

            dst_rst_sync_q <= {dst_rst_sync_q[0], 1'b1};

        end
    end


    // Resets internos sincronizados.
    assign src_rst_n = src_rst_sync_q[1];
    assign dst_rst_n = dst_rst_sync_q[1];


    // =====================================================
    // 5. DETECCAO DE ALTERACOES NO STATUS
    // =====================================================

    // Identifica uma alteracao em qualquer um
    // dos 13 bits do barramento de status.

    assign status_changed =
        (status_current != status_last_sent_q);


    // =====================================================
    // 6. IDENTIFICACAO DO STATUS TERMINAL
    // =====================================================

    // Uma operacao termina quando o AES nao esta
    // ocupado e sinaliza conclusao ou erro.

    assign status_terminal =
        !aes_busy_i &&
        (aes_done_i || aes_error_i);


    // =====================================================
    // 7. CONTROLE DA TRANSMISSAO DO STATUS
    // =====================================================

    // Publica uma atualizacao quando:
    // - O reset da origem estiver liberado;
    // - Existir uma operacao em acompanhamento;
    // - Nao estiver sendo iniciado um novo comando;
    // - O mecanismo CDC estiver disponivel;
    // - Existir uma alteracao ou um status terminal.

    assign status_tx_start =
        src_rst_n &&
        tracking_q &&
        !aes_start_i &&
        status_tx_ready &&
        (status_changed || status_terminal);


    // =====================================================
    // 8. ACOMPANHAMENTO DA OPERACAO
    // =====================================================

    always_ff @(posedge sys_clk_i or negedge src_rst_n) begin

        if (!src_rst_n) begin

            tracking_q         <= 1'b0;
            status_last_sent_q <= '0;

        end
        else begin

            // Inicio de uma nova operacao.
            if (aes_start_i) begin

                tracking_q <= 1'b1;

            end

            // Atualizacao aceita pelo mecanismo CDC.
            else if (status_tx_start && status_tx_ready) begin

                // Registra o ultimo status aceito.
                status_last_sent_q <= status_current;

                // Encerra o acompanhamento somente
                // apos a aceitacao do status terminal.
                if (status_terminal) begin

                    tracking_q <= 1'b0;

                end

            end

        end
    end


    // =====================================================
    // 9. INDICACAO DE DISPONIBILIDADE DO CDC
    // =====================================================

    // O CDC esta completamente livre quando:
    // - O reset estiver liberado;
    // - Nao existir uma operacao em acompanhamento;
    // - Nao existir um novo START;
    // - O transporte tiver concluido o handshake.

    always_ff @(posedge sys_clk_i or negedge src_rst_n) begin
        if (!src_rst_n) begin
            status_idle_o <= 1'b0;
        end
        else begin
            status_idle_o <=
                !tracking_q &&
                !aes_start_i &&
                status_tx_ready;
        end
    end

    // =====================================================
    // 10. MECANISMO DE TRANSPORTE CDC
    // =====================================================

    // Reutilizacao do mecanismo generico de CDC
    // desenvolvido para a transferencia de comandos.
    //
    // Neste caso:
    // Origem  = dominio AES (sys_clk).
    // Destino = dominio always-on (clk).
    // Dados   = status do AES + epoch (13 bits).

    minisoc_cdc_cmd #(

        .DATA_WIDTH(STATUS_WIDTH)

    ) u_status_transport (

        // Clocks e reset global.
        .src_clk_i   (sys_clk_i),
        .dst_clk_i   (clk_i),
        .rst_n_i     (rst_n_i),

        // Interface de origem.
        .src_start_i (status_tx_start),
        .src_data_i  (status_current),
        .src_ready_o (status_tx_ready),

        // Interface de destino.
        .dst_ready_i (dst_rst_n),
        .dst_start_o (status_rx_start),
        .dst_data_o  (status_rx_data)

    );


    // =====================================================
    // 11. RECEPCAO DO STATUS NO DOMINIO ALWAYS-ON
    // =====================================================

    always_ff @(posedge clk_i or negedge dst_rst_n) begin

        if (!dst_rst_n) begin

            status_out_q    <= '0;
            status_update_o <= 1'b0;

        end
        else begin

            // Pulso de atualizacao com duracao de um ciclo.
            status_update_o <= 1'b0;

            // Captura do status entregue pelo transporte.
            if (status_rx_start) begin

                status_out_q    <= status_rx_data;
                status_update_o <= 1'b1;

            end

        end
    end


    // =====================================================
    // 12. DISPONIBILIZACAO DAS SAIDAS DE STATUS
    // =====================================================

    assign spi_busy_o        = status_out_q[0];
    assign spi_done_o        = status_out_q[1];
    assign spi_error_o       = status_out_q[2];
    assign spi_blocks_done_o = status_out_q[11:3];
    assign spi_epoch_o       = status_out_q[12];

endmodule
