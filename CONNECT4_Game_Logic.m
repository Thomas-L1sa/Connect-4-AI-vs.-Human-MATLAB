% CONNECT4 (6x7) with single-axis stepper control, physical or simulation.
% Developed by Thomas Lisa for ENG ME360, Electromechanical Product Design
% - Human player chooses color (red or blue) each game
% - Magnet control enables pick-up & release of game pieces at correct locations
% - red & blue pieces picked at opposite ends
% - If serial port can't be opened, runs in simulation mode and prints commands
% - At game end prints move history in two columns (Human | AI) and offers replay

% main function
function CONNECT4_Game_Logic()
    % ----------------- USER PARAMETERS ----------------------------------
    params.com_port = "COM3";     % test with Repetier-Host to determine correct port
    params.baud     = 250000;
    params.serial_timeout = 2;   % time designated to connect to port

    params.use_serial_if_available = true; % attempt a serial connection if true
    params.print_sim = true;    % print simulated G-code lines

    % Pickup X positions - opposite ends
    params.x_red_pickup  = 0;
    params.x_blue_pickup = 270;

    % Map 7 columns to X coordinates (update to real col loc's from testing)
    params.column_x = [40, 73, 106, 139, 173, 206, 239];

    % feedrate for motion, tested that <=500 is too slow (keep testing)
    params.feedrate = 1000;

    % Example magnet commands - update as needed for real magnet control
    % Magnet commands for your controller (set to '' to skip)
    params.magnet_on_cmd  = 'M42 P9 S255';
    params.magnet_off_cmd = 'M42 P9 S0';

    % Motion timing / behavior
    params.pause_between_cmds = 0.1;  % pause between each sent action in sec

    params.return_to_pickup_after_drop = false; % return to pickup X after each drop when true

    % AI strength
    params.ai_depth = 4;  % minimax depth (4 is a good balance, skilled AI)

    % ----------------- END OF PARAMETERS --------------------------------


    % ----------------- START: attempt serial or fall back to sim -----------------
    sp = [];
    serial_ok = false;
    if params.use_serial_if_available
        try
            sp = serialport(params.com_port, params.baud, "Timeout", params.serial_timeout);
            configureTerminator(sp, "LF"); % allows MATLAB to read/write serial port
            pause(0.5);
            % try reading two startup lines (non-fatal if none)
            if sp.NumBytesAvailable > 0
                while sp.NumBytesAvailable > 0
                    line = readline(sp);
                    fprintf('[BOARD STARTUP] %s\n', strtrim(line));
                end
            end
            serial_ok = true;
            params.print_sim = false;
            fprintf('Serial opened on %s @ %d\n', params.com_port, params.baud);
        catch ME % if unable to open serial port, print error message
            warning('Could not open serial port %s: %s. Running in SIMULATION mode.', params.com_port, ME.message);
            serial_ok = false;
            if ~isempty(sp), clear sp; end
            sp = [];
        end
    else
        fprintf('Serial disabled by user: running in SIMULATION mode.\n');
    end

    % GAME LOOP 
    playAgain = true;
    while playAgain
        % Let human pick color
        humanColor = choose_human_color(); % returns 1 for red, 2 for blue
        aiColor = 3 - humanColor;

        % Initialize board: row 1 is bottom, row 6 is top (we will store bottom at index 1)
        ROWS = 6; COLS = 7;
        board = zeros(ROWS, COLS); % initializes array size of game board; 0 empty, 1 red, 2 blue

        % trackers for move history (store column nums in order)
        histHuman = []; % human's column numbers in order
        histAI    = []; % AI's column numbers in order

        currentPlayer = 1; % Set red to always start first (classic Connect 4). blue always 2nd
        fprintf('\nGame start: red goes first (standard). Human is %s.\n', color_name(humanColor));

        %gameOver = false;
        while true
            display_board_terminal(board);
            if currentPlayer == humanColor
                % human player turn
                col = ask_human_column(board);
                board = drop_piece_to_board(board, col, humanColor);
                histHuman(end+1) = col;

                % send pick & drop (red pickup if humanColor==1 else blue pickup)
                if humanColor == 1
                    xPickup = params.x_red_pickup;
                else
                    xPickup = params.x_blue_pickup;
                end
                send_pick_drop(sp, params, serial_ok, xPickup, params.column_x(col), params.feedrate);
                fprintf("Human move sent");

                % Check win/draw
                if check_win(board, humanColor)
                    display_board_terminal(board);
                    fprintf('\n*** HUMAN (%s) WINS! ***\n', color_name(humanColor));
                    %gameOver = true; 
                    break;
                end

                if all(board(ROWS, :) ~= 0) % top row filled -> board full
                    display_board_terminal(board);
                    fprintf('\n*** DRAW: Board is full ***\n');
                    %gameOver = true; 
                    break;
                end

            else
                % AI's turn
                fprintf('AI thinking...\n');
                [ai_col, ai_score] = ai_choose_move(board, aiColor, params.ai_depth);
                fprintf('AI chooses column %d (score %.1f)\n', ai_col, ai_score);
                board = drop_piece_to_board(board, ai_col, aiColor);
                histAI(end+1) = ai_col;

                % send pick & drop for AI (blue pickup if aiColor==2 else red)
                if aiColor == 1
                    xPickup = params.x_red_pickup;
                else
                    xPickup = params.x_blue_pickup;
                end
                send_pick_drop(sp, params, serial_ok, xPickup, params.column_x(ai_col), params.feedrate);
                fprintf("AI move sent\n");

                % Check win/draw
                if check_win(board, aiColor)
                    display_board_terminal(board);
                    fprintf('\n*** AI (%s) WINS! ***\n', color_name(aiColor));
                    %gameOver = true; 
                    break;
                end

                if all(board(ROWS, :) ~= 0)
                    display_board_terminal(board);
                    fprintf('\n*** DRAW: Board is full ***\n');
                    %gameOver = true; 
                    break;
                end
            end
            % switch player: red(1)<->blue(2)
            currentPlayer = 3 - currentPlayer;
        end % single game loop

        % Show move history in two columns Human | AI
        fprintf('\nMove history (left=Human, right=AI). Each entry is column number played.\n');
        maxlen = max(length(histHuman), length(histAI));
        fprintf('  Human  |   AI\n');
        fprintf('----------------\n');
        for k = 1:maxlen
            hstr = ' ';
            astr = ' ';
            if k <= length(histHuman)
               hstr = sprintf('%2d', histHuman(k)); 
            end
            
            if k <= length(histAI)
               astr = sprintf('%2d', histAI(k));    
            end
            fprintf('   %s    |   %s\n', hstr, astr);
        end
        fprintf('\n');

        % Close serial if it was opened and we intend to reset between games
        if serial_ok && ~isempty(sp)
            % to avoid leftover state, close and reopen next game if applicable
            clear sp;
            sp = [];
            serial_ok = false; % require reopen on next loop if requested
            fprintf('(Serial connection closed; it will be reopened if available next game.)\n');
        end

        % Play again and allow color change
        answer = input('Play again? (y/n): ', 's');
        if isempty(answer) || lower(answer(1)) ~= 'y'
            playAgain = false;
            fprintf('Thanks for playing — exiting.\n');

        else
            playAgain = true;
            % Try to reopen serial for next game if desired
            if params.use_serial_if_available
                try
                    sp = serialport(params.com_port, params.baud, "Timeout", params.serial_timeout);
                    configureTerminator(sp, "LF");
                    pause(0.2);
                    serial_ok = true;
                    fprintf('Reopened serial on %s.\n', params.com_port);

                catch
                    serial_ok = false;
                    sp = [];
                end
            end
        end
    end % playAgain loop

    % ensure serial closed on exit
    if exist('sp','var') && ~isempty(sp)
        clear sp;
    end
end % end of main loop

% ---------------- Helper subfunctions ----------------

function nm = color_name(code)
    if code == 1 
        nm = 'red'; 
    else 
        nm = 'blue'; 
    end
end

function col = choose_human_color()
    % Ask human which color they want at game start. Return 1 (red) or 2 (blue)
    while true
        s = input('Choose your color: 1 = red (goes first), 2 = blue (goes second): ');
        if isempty(s), continue; end
        if s == 1 || s == 2
            col = s; return;
        end
    end
end

function display_board_terminal(board)
    % print the board with top row first, using (R),(B),(.) chars
    ROWS = size(board,1); COLS = size(board,2);
    for c=1:COLS
        fprintf(' %d', c); 
    end
    fprintf('\n');
    
    for r = ROWS:-1:1
        fprintf('%d ', r);
        for c=1:COLS
            v = board(r,c);
            if v == 0
                ch = '.';
            elseif v == 1
                ch = 'R';
            else
                ch = 'B';
            end
            fprintf(' %s', ch);
        end
        fprintf('\n');
    end
    fprintf('\n');
end

function board = drop_piece_to_board(board, col, player)
    % Drops piece to the lowest available row (row 1 bottom -> row 6 top)
    for r = 1:size(board,1)
        if board(r,col) == 0
            board(r,col) = player;
            return;
        end
    end
    error('Attempt to drop into full column');
end

function col = ask_human_column(board)
    % Prompt human for a valid column number 1 to 7 that is not full
    COLS = size(board,2);
    while true
        s = input(sprintf('Your move - choose column (1 to %d): ', COLS));
        % check if user sent empty space or non-integer
        if isempty(s) || ~isnumeric(s) || ~isscalar(s), fprintf('Enter a number.\n'); continue; end
        
        c = round(s); % ensure number is properly set to int

        % check if given column num is out of range
        if c < 1 || c > COLS, fprintf('Out of range.\n'); continue; end

        % check if assoc. column is already full
        if board(end, c) ~= 0 && all(board(:,c) ~= 0)
            fprintf('Column %d is full. Pick another.\n', c); continue;
        end

        col = c; 
        
        return;
    end
end

function send_pick_drop(sp, params, serial_ok, x_pickup, x_target, feedrate)
    % Build G-code lines for the pick->move->drop sequence and either 
    % send them to serial or print them for simulation.
    lines = {};
    lines{end+1} = sprintf('G1 X%.3f F%d', x_pickup, feedrate);    % move to pickup

    % check if valid magnet command exists, then add to action to queue if yes
    if ~isempty(params.magnet_on_cmd)
        lines{end+1} = params.magnet_on_cmd; 
        lines{end+1} = sprintf('G4 P%.3f', 1000); % add 1000 ms pause after turning on magnet
    end

    lines{end+1} = sprintf('G1 X%.3f F%d', x_target, feedrate);    % move to target column
    lines{end+1} = sprintf('G4 P%.3f', 500);  % add 1000 ms pause after reaching column
    
    % checks if magnet off command exists, then add action to queue if yes
    if ~isempty(params.magnet_off_cmd)
        lines{end+1} = params.magnet_off_cmd; 
        lines{end+1} = sprintf('G4 P%.3f', 1000);  % add 1000 ms pause after turning off magnet
    end

    % if user sets magnet to return to pickup after drop
    if params.return_to_pickup_after_drop
        lines{end+1} = sprintf('G1 X%.3f F%d', x_pickup, feedrate);
    % are below lines necessary? TEST
    %else
    %   lines{end+1} = sprintf('G1 X%.3f F500', params.x_red_pickup); % default safe
    end

    for i = 1:numel(lines) % for loop from 1 to size of lines "queue"
        cmd = lines{i}; % sets cmd var to action within queue
        fprintf(cmd);
        if startsWith(strtrim(cmd), ';')
            if params.print_sim, fprintf('[SIM] %s\n', cmd); 
            end
            pause(params.pause_between_cmds);
            continue;
        end

        if serial_ok && ~isempty(sp) % if serial open and accessible
            try
                writeline(sp, cmd); % writes each action from queue to serial
                if ~params.print_sim, fprintf('[SERIAL OUT] %s\n', cmd); end
                pause(params.pause_between_cmds);
                % optional readback (non-blocking)
                if sp.NumBytesAvailable > 0
                    resp = readline(sp);
                    if ~params.print_sim, fprintf('[SERIAL IN] %s\n', strtrim(resp)); end
                end

            catch ME % if unable to write to serial port, print error msg
                warning(E.identifier, 'Serial write failed: %s', E.message);
            end

        else
            % SIMULATION: print the G-code line to the terminal
            if params.print_sim, fprintf('[SIM] %s\n', cmd); end
            pause(params.pause_between_cmds);
        end
    end
end

% function to check win condition after each turn
function win = check_win(board, player)
    % Check horizontal, vertical, and diagonal 4-in-a-row (works with bottom at row 1)
    R = size(board,1); C = size(board,2);
    need = 4;
    win = false;

    % horizontal (iterate each row)
    for r = 1:R
        for c = 1:(C-need+1)
            if all(board(r, c:c+need-1) == player), win = true; return; end
        end
    end

    % vertical
    for c = 1:C
        for r = 1:(R-need+1)
            if all(board(r:r+need-1, c) == player), win = true; return; end
        end
    end

    % diagonal up-right (/)
    for r = 1:(R-need+1)
        for c = 1:(C-need+1)
            seq = zeros(1,need);
            for k = 1:need, seq(k) = board(r+k-1, c+k-1); end
            if all(seq == player), win = true; return; end
        end
    end

    % diagonal down-right (\)
    for r = need:R
        for c = 1:(C-need+1)
            seq = zeros(1,need);
            for k = 1:need, seq(k) = board(r-k+1, c+k-1); end
            if all(seq == player), win = true; return; end
        end
    end
end

% ---------------- AI: Minimax with alpha-beta pruning ----------------
% outputs best column and associated score for AI based on minimax
% optimization. Higher the score, better the move
% [utilized existing resources for assistance]
function [best_col, best_score] = ai_choose_move(board, aiPlayer, maxDepth)
    % Returns best column and score for AI
    % Simple move ordering: center first improves pruning
    C = size(board,2); % sets C to size of board cols
    best_score = -inf;
    best_col = -1;
    center = ceil(C/2);
    order = [center, center-1:-1:1, center+1:1:C];
    order = order(order >= 1 & order <= C);

    % checks all cols 
    for c = order
        if all(board(:,c) ~= 0), continue; end % column full
        tmp = board;
        tmp = drop_piece_to_board(tmp, c, aiPlayer);
        score = minimax(tmp, maxDepth-1, false, aiPlayer, -inf, inf);
        if score > best_score
            best_score = score;
            best_col = c;
        end
    end

    if best_col == -1 % fallback (shouldn't happen)
        avail = find(~all(board ~= 0, 1));
        best_col = avail(randi(numel(avail)));
        best_score = 0;
    end
end

% minimax optimization with alpha-beta pruning
function val = minimax(board, depth, maximizingPlayer, aiPlayer, alpha, beta)
    opp = 3 - aiPlayer;
    if check_win(board, aiPlayer)
        val = 1e6 + depth;
    return;
    elseif check_win(board, opp)
        val = -1e6 - depth;
        return;
    elseif all(board(:,1) ~= 0) && all(board(:,2) ~= 0) && all(board(:,3) ~= 0) && all(board(:,4) ~= 0) ...
            && all(board(:,5) ~= 0) && all(board(:,6) ~= 0) && all(board(:,7) ~= 0) || depth == 0
        val = evaluate_board(board, aiPlayer); 
        return;
    end

    C = size(board,2);
    if maximizingPlayer
        v = -inf;
        for c = 1:C
            if all(board(:,c) ~= 0), continue; end
            tmp = board; tmp = drop_piece_to_board(tmp, c, aiPlayer);
            v = max(v, minimax(tmp, depth-1, false, aiPlayer, alpha, beta));
            alpha = max(alpha, v);
            if alpha >= beta, break; end
        end
        val = v;

    else
        v = inf;
        for c = 1:C
            if all(board(:,c) ~= 0), continue; end
            tmp = board; tmp = drop_piece_to_board(tmp, c, opp);
            v = min(v, minimax(tmp, depth-1, true, aiPlayer, alpha, beta));
            beta = min(beta, v);
            if alpha >= beta, break; end
        end
        val = v;
    end
end

function score = evaluate_board(board, aiPlayer)
    % Heuristic score: center preference plus window scoring
    opp = 3 - aiPlayer;
    score = 0;
    C = size(board,2);
    center_col = ceil(C/2);
    score = score + 6 * sum(board(:, center_col) == aiPlayer);

    windows = collect_windows(board, 4);
    for i = 1:numel(windows)
        w = windows{i};
        score = score + window_score(w, aiPlayer, opp);
    end
end

% checks the score/value of decisions for ai 
function val = window_score(w, aiPlayer, opp)
    my = sum(w == aiPlayer);
    yo = sum(w == opp);
    empty = sum(w == 0);
    val = 0;
    if my == 4, val = val + 1000; end
    if my == 3 && empty == 1, val = val + 100; end
    if my == 2 && empty == 2, val = val + 5; end
    if yo == 3 && empty == 1, val = val - 80; end
    if yo == 2 && empty == 2, val = val - 4; end
end

function wins = collect_windows(board, k)
    R = size(board,1); C = size(board,2);
    wins = {};

    % horizontal
    for r = 1:R
        for c = 1:(C-k+1)
            wins{end+1} = board(r, c:c+k-1); 
        end 
    end

    % vertical
    for c = 1:C
        for r = 1:(R-k+1)
            wins{end+1} = board(r:r+k-1, c)';
        end
    end

    % diag down-right (\)
    for r = k:R
        for c = 1:(C-k+1)
            v = zeros(1,k);
            for t = 1:k, v(t) = board(r-t+1, c+t-1); 
            end
            wins{end+1} = v;
        end
    end

    % diag up-right (/)
    for r = 1:(R-k+1)
        for c = 1:(C-k+1)
            v = zeros(1,k);
            for t = 1:k, v(t) = board(r+t-1, c+t-1); 
            end
            wins{end+1} = v;
        end
    end
end