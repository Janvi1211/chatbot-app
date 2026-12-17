({
    DIFF_CLUES: { easy: 40, medium: 32, hard: 26, expert: 22 },

    // map of componentGlobalId -> keydown listener, so multiple instances
    // of this component on one page don't collide (helper.js is shared
    // across all instances of a component type in Aura).
    keyListenerMap: {},

    /* ---------------- Sudoku generation & solving ---------------- */

    emptyGrid: function () {
        var g = [];
        for (var i = 0; i < 9; i++) {
            g.push([0, 0, 0, 0, 0, 0, 0, 0, 0]);
        }
        return g;
    },

    isSafe: function (grid, r, c, v) {
        for (var i = 0; i < 9; i++) {
            if (grid[r][i] === v) return false;
            if (grid[i][c] === v) return false;
        }
        var br = Math.floor(r / 3) * 3;
        var bc = Math.floor(c / 3) * 3;
        for (var i2 = 0; i2 < 3; i2++) {
            for (var j2 = 0; j2 < 3; j2++) {
                if (grid[br + i2][bc + j2] === v) return false;
            }
        }
        return true;
    },

    shuffle: function (arr) {
        for (var i = arr.length - 1; i > 0; i--) {
            var j = Math.floor(Math.random() * (i + 1));
            var tmp = arr[i];
            arr[i] = arr[j];
            arr[j] = tmp;
        }
        return arr;
    },

    fillGrid: function (grid) {
        for (var pos = 0; pos < 81; pos++) {
            var r = Math.floor(pos / 9);
            var c = pos % 9;
            if (grid[r][c] !== 0) continue;
            var nums = this.shuffle([1, 2, 3, 4, 5, 6, 7, 8, 9]);
            for (var i = 0; i < nums.length; i++) {
                var v = nums[i];
                if (this.isSafe(grid, r, c, v)) {
                    grid[r][c] = v;
                    if (this.fillGrid(grid)) return true;
                    grid[r][c] = 0;
                }
            }
            return false;
        }
        return true;
    },

    countSolutions: function (grid, cap) {
        var self = this;
        var count = 0;
        function backtrack() {
            if (count >= cap) return;
            var r = -1, c = -1;
            for (var i = 0; i < 9 && r === -1; i++) {
                for (var j = 0; j < 9; j++) {
                    if (grid[i][j] === 0) { r = i; c = j; break; }
                }
            }
            if (r === -1) { count++; return; }
            for (var v = 1; v <= 9; v++) {
                if (self.isSafe(grid, r, c, v)) {
                    grid[r][c] = v;
                    backtrack();
                    grid[r][c] = 0;
                    if (count >= cap) return;
                }
            }
        }
        backtrack();
        return count;
    },

    generatePuzzle: function (diff) {
        var solution = this.emptyGrid();
        this.fillGrid(solution);

        var puzzle = solution.map(function (row) { return row.slice(); });
        var cells = this.shuffle(Array.from({ length: 81 }, function (_, i) { return i; }));
        var targetClues = this.DIFF_CLUES[diff] || 32;
        var clues = 81;

        for (var k = 0; k < cells.length; k++) {
            if (clues <= targetClues) break;
            var pos = cells[k];
            var r = Math.floor(pos / 9);
            var c = pos % 9;
            if (puzzle[r][c] === 0) continue;
            var backup = puzzle[r][c];
            puzzle[r][c] = 0;

            var testGrid = puzzle.map(function (row) { return row.slice(); });
            var solCount = this.countSolutions(testGrid, 2);
            if (solCount === 1) {
                clues--;
            } else {
                puzzle[r][c] = backup;
            }
        }
        return { puzzle: puzzle, solution: solution };
    },

    /* ---------------- Game state ---------------- */

    newCaseNumber: function () {
        return 'No. ' + (1000 + Math.floor(Math.random() * 8999));
    },

    buildBoard: function (cmp, puzzle, solution) {
        var board = [];
        var flatSolution = [];
        for (var r = 0; r < 9; r++) {
            for (var c = 0; c < 9; c++) {
                var idx = r * 9 + c;
                flatSolution[idx] = solution[r][c];
                var val = puzzle[r][c];
                var baseClasses = [];
                if (c === 2 || c === 5) baseClasses.push('thick-right');
                if (r === 2 || r === 5) baseClasses.push('thick-bottom');
                board.push({
                    index: idx,
                    r: r,
                    c: c,
                    value: val,
                    given: val !== 0,
                    notes: [false, false, false, false, false, false, false, false, false],
                    hasNotes: false,
                    notesDisplay: ['', '', '', '', '', '', '', '', ''],
                    baseClasses: baseClasses.join(' '),
                    classes: baseClasses.join(' ') + (val !== 0 ? ' given' : '')
                });
            }
        }
        cmp.set("v.solutionGrid", flatSolution);
        cmp.set("v.board", board);
    },

    newGame: function (cmp, diff) {
        this.stopTimer(cmp);
        var gen = this.generatePuzzle(diff);
        this.buildBoard(cmp, gen.puzzle, gen.solution);
        cmp.set("v.selectedIndex", -1);
        cmp.set("v.historyStack", []);
        cmp.set("v.errorCount", 0);
        cmp.set("v.showOverlay", false);
        cmp.set("v.caseNumber", this.newCaseNumber());
        cmp.set("v.elapsedSeconds", 0);
        cmp.set("v.timerDisplay", "00:00");
        this.refreshDisplay(cmp);
        this.updateNumpad(cmp);
        this.startTimer(cmp);
    },

    refreshDisplay: function (cmp) {
        var board = cmp.get("v.board");
        var selectedIndex = cmp.get("v.selectedIndex");
        var solution = cmp.get("v.solutionGrid");
        var selVal = selectedIndex >= 0 ? board[selectedIndex].value : 0;
        var selR = selectedIndex >= 0 ? board[selectedIndex].r : -1;
        var selC = selectedIndex >= 0 ? board[selectedIndex].c : -1;

        for (var i = 0; i < board.length; i++) {
            var cell = board[i];
            var cls = [cell.baseClasses];

            if (cell.given) {
                cls.push('given');
            } else if (cell.value !== 0) {
                cls.push('user');
                if (cell.value !== solution[i]) cls.push('error');
            }

            if (selectedIndex >= 0) {
                if (i === selectedIndex) {
                    cls.push('selected');
                } else if (
                    cell.r === selR ||
                    cell.c === selC ||
                    (Math.floor(cell.r / 3) === Math.floor(selR / 3) &&
                        Math.floor(cell.c / 3) === Math.floor(selC / 3))
                ) {
                    cls.push('peer');
                }
                if (selVal !== 0 && cell.value === selVal) {
                    cls.push('same-value');
                }
            }
            cell.classes = cls.join(' ');

            var hasNotes = false;
            var notesDisplay = [];
            for (var n = 0; n < 9; n++) {
                if (cell.value === 0 && cell.notes[n]) {
                    hasNotes = true;
                    notesDisplay.push(String(n + 1));
                } else {
                    notesDisplay.push('');
                }
            }
            cell.hasNotes = hasNotes;
            cell.notesDisplay = notesDisplay;
        }
        cmp.set("v.board", board);
    },

    selectCell: function (cmp, idx) {
        cmp.set("v.selectedIndex", idx);
        this.refreshDisplay(cmp);
    },

    pushHistory: function (cmp, idx) {
        var board = cmp.get("v.board");
        var history = cmp.get("v.historyStack");
        var cell = board[idx];
        history.push({
            index: idx,
            prevValue: cell.value,
            prevNotes: cell.notes.slice()
        });
        if (history.length > 200) history.shift();
        cmp.set("v.historyStack", history);
    },

    setValue: function (cmp, val) {
        var idx = cmp.get("v.selectedIndex");
        if (idx < 0) return;
        var board = cmp.get("v.board");
        var cell = board[idx];
        if (cell.given) return;

        this.pushHistory(cmp, idx);

        var notesMode = cmp.get("v.notesMode");
        if (notesMode) {
            if (val === 0) {
                cell.notes = [false, false, false, false, false, false, false, false, false];
            } else if (cell.value === 0) {
                cell.notes[val - 1] = !cell.notes[val - 1];
            }
        } else {
            cell.value = val;
            if (val !== 0) {
                cell.notes = [false, false, false, false, false, false, false, false, false];
                var solution = cmp.get("v.solutionGrid");
                if (val !== solution[idx]) {
                    cmp.set("v.errorCount", cmp.get("v.errorCount") + 1);
                }
            }
        }
        cmp.set("v.board", board);
        this.refreshDisplay(cmp);
        this.updateNumpad(cmp);
        this.checkWin(cmp);
    },

    undo: function (cmp) {
        var history = cmp.get("v.historyStack");
        var last = history.pop();
        if (!last) return;
        cmp.set("v.historyStack", history);
        var board = cmp.get("v.board");
        board[last.index].value = last.prevValue;
        board[last.index].notes = last.prevNotes;
        cmp.set("v.board", board);
        cmp.set("v.selectedIndex", last.index);
        this.refreshDisplay(cmp);
        this.updateNumpad(cmp);
    },

    giveHint: function (cmp) {
        var idx = cmp.get("v.selectedIndex");
        if (idx < 0) return;
        var board = cmp.get("v.board");
        var cell = board[idx];
        if (cell.given) return;
        this.pushHistory(cmp, idx);
        var solution = cmp.get("v.solutionGrid");
        cell.value = solution[idx];
        cell.notes = [false, false, false, false, false, false, false, false, false];
        cmp.set("v.board", board);
        this.refreshDisplay(cmp);
        this.updateNumpad(cmp);
        this.checkWin(cmp);
    },

    updateNumpad: function (cmp) {
        var board = cmp.get("v.board");
        var counts = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        for (var i = 0; i < board.length; i++) {
            var v = board[i].value;
            if (v !== 0) counts[v]++;
        }
        var numpad = [];
        for (var n = 1; n <= 9; n++) {
            var remaining = 9 - counts[n];
            numpad.push({ num: n, remaining: remaining, badge: remaining > 0 ? String(remaining) : '\u2713' });
        }
        cmp.set("v.numpad", numpad);
    },

    checkWin: function (cmp) {
        var board = cmp.get("v.board");
        var solution = cmp.get("v.solutionGrid");
        for (var i = 0; i < board.length; i++) {
            if (board[i].value !== solution[i]) return;
        }
        this.stopTimer(cmp);
        cmp.set("v.winTime", "Time: " + cmp.get("v.timerDisplay"));
        cmp.set("v.winErrors", "Errors: " + cmp.get("v.errorCount"));
        cmp.set("v.showOverlay", true);
    },

    /* ---------------- Timer ---------------- */

    startTimer: function (cmp) {
        var id = window.setInterval($A.getCallback(function () {
            if (!cmp.isValid()) { window.clearInterval(id); return; }
            var sec = cmp.get("v.elapsedSeconds") + 1;
            cmp.set("v.elapsedSeconds", sec);
            var m = Math.floor(sec / 60);
            var s = sec % 60;
            var mm = (m < 10 ? '0' : '') + m;
            var ss = (s < 10 ? '0' : '') + s;
            cmp.set("v.timerDisplay", mm + ':' + ss);
        }), 1000);
        cmp.set("v.timerId", id);
    },

    stopTimer: function (cmp) {
        var id = cmp.get("v.timerId");
        if (id) window.clearInterval(id);
    },

    /* ---------------- Keyboard support ---------------- */

    attachKeyListener: function (cmp) {
        var helper = this;
        var gid = cmp.getGlobalId();
        if (this.keyListenerMap[gid]) return;
        var listener = function (evt) { helper.handleKey(cmp, evt); };
        this.keyListenerMap[gid] = listener;
        window.addEventListener('keydown', listener);
    },

    detachKeyListener: function (cmp) {
        var gid = cmp.getGlobalId();
        var listener = this.keyListenerMap[gid];
        if (listener) {
            window.removeEventListener('keydown', listener);
            delete this.keyListenerMap[gid];
        }
    },

    handleKey: function (cmp, evt) {
        if (!cmp.isValid()) return;
        var idx = cmp.get("v.selectedIndex");
        if (idx < 0) return;
        var key = evt.key;
        if (key >= '1' && key <= '9') {
            this.setValue(cmp, parseInt(key, 10));
        } else if (key === 'Backspace' || key === 'Delete' || key === '0') {
            this.setValue(cmp, 0);
        } else {
            var board = cmp.get("v.board");
            var r = board[idx].r;
            var c = board[idx].c;
            var nr = r, nc = c;
            if (key === 'ArrowUp') nr = Math.max(0, r - 1);
            else if (key === 'ArrowDown') nr = Math.min(8, r + 1);
            else if (key === 'ArrowLeft') nc = Math.max(0, c - 1);
            else if (key === 'ArrowRight') nc = Math.min(8, c + 1);
            else return;
            evt.preventDefault();
            this.selectCell(cmp, nr * 9 + nc);
        }
    }
})