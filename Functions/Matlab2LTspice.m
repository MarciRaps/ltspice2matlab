function [netlist, netlistFile] = Matlab2LTspice(filename, parameters)
%MATLAB2LTSPICE Update LTspice .param values in a netlist.
%   NETLIST = MATLAB2LTSPICE(FILENAME, PARAMETERS) reads the .net file
%   associated with FILENAME and updates the named parameters. FILENAME may
%   be an LTspice .asc schematic or .net netlist. PARAMETERS must be a table
%   with columns named Variable and Value. Each Variable must be defined in
%   a .param or .step param directive. Scalar values create or update .param
%   directives; vectors create or update .step param list directives. The
%   file is not changed if any requested parameter is missing.
%
%   If the .net file does not exist, the user is asked whether to run the
%   schematic in LTspice. Choosing No (or closing the prompt) returns an
%   empty NETLIST and NETLISTFILE.
%
%   [NETLIST, NETLISTFILE] also returns the resulting netlist text and path.
%   Set the LTSPICE_EXECUTABLE environment variable to override executable
%   discovery when LTspice is installed in a non-standard location.

    narginchk(2, 2);
    if ~(ischar(filename) || (isstring(filename) && isscalar(filename)))
        error('Matlab2LTspice:InvalidFilename', ...
            'Filename must be a character vector or scalar string.');
    end
    filename = char(filename);
    if isempty(filename)
        error('Matlab2LTspice:InvalidFilename', 'Filename cannot be empty.');
    end
    validateParameters(parameters);

    [folder, name, extension] = fileparts(filename);
    if isempty(folder)
        folder = pwd;
    end
    if strcmpi(extension, '.asc')
        schematicFile = fullfile(folder, [name extension]);
        netlistFile = fullfile(folder, [name '.net']);
    elseif strcmpi(extension, '.net')
        schematicFile = fullfile(folder, [name '.asc']);
        netlistFile = fullfile(folder, [name extension]);
    else
        error('Matlab2LTspice:UnsupportedFileType', ...
            'Select an LTspice .asc schematic or .net netlist.');
    end

    if exist(netlistFile, 'file') ~= 2
        if exist(schematicFile, 'file') ~= 2
            error('Matlab2LTspice:FileNotFound', ...
                'Neither the netlist nor its schematic exists: "%s".', filename);
        end

        answer = questdlg( ...
            sprintf('No netlist was found for:\n%s\n\nRun this schematic in LTspice now?', schematicFile), ...
            'LTspice netlist not found', 'Yes', 'No', 'No');
        if ~strcmp(answer, 'Yes')
            netlist = '';
            netlistFile = '';
            return;
        end

        executable = findLTspiceExecutable();
        if isempty(executable)
            error('Matlab2LTspice:LTspiceNotFound', ...
                ['LTspice could not be found. Install LTspice or set the ' ...
                 'LTSPICE_EXECUTABLE environment variable to its executable path.']);
        end

        command = sprintf('"%s" -b "%s"', executable, schematicFile);
        [status, output] = system(command);
        if status ~= 0
            error('Matlab2LTspice:SimulationFailed', ...
                'LTspice failed to simulate "%s". Output: %s', ...
                schematicFile, strtrim(output));
        end

        if exist(netlistFile, 'file') ~= 2
            error('Matlab2LTspice:NetlistNotCreated', ...
                'LTspice completed, but did not create the expected netlist "%s".', ...
                netlistFile);
        end
    end

    try
        originalNetlist = fileread(netlistFile);
    catch exception
        error('Matlab2LTspice:ReadFailed', ...
            'Could not read netlist "%s": %s', netlistFile, exception.message);
    end

    updatedNetlist = originalNetlist;
    missingParameters = cell(0, 1);
    for parameterIndex = 1:height(parameters)
        variable = char(parameters{parameterIndex, 'Variable'});
        values = parameterValuesToText(parameters{parameterIndex, 'Value'});
        [updatedNetlist, found] = replaceParameter( ...
            updatedNetlist, variable, values);
        if ~found
            missingParameters{end + 1, 1} = variable; %#ok<AGROW>
        end
    end

    if ~isempty(missingParameters)
        netlist = originalNetlist;
        warning('Matlab2LTspice:ParameterNotFound', ...
            'Parameter(s) not found in the netlist; file was not modified: %s', ...
            strjoin(missingParameters, ', '));
        return;
    end

    if ~strcmp(updatedNetlist, originalNetlist)
        writeNetlist(netlistFile, updatedNetlist);
    end
    netlist = updatedNetlist;
end

function validateParameters(parameters)
    if ~istable(parameters) || ...
            ~all(ismember({'Variable', 'Value'}, parameters.Properties.VariableNames))
        error('Matlab2LTspice:InvalidParameters', ...
            'Parameters must be a table with columns named Variable and Value.');
    end

    if ~iscellstr(parameters.Variable) && ...
            ~(isstring(parameters.Variable) && iscolumn(parameters.Variable))
        error('Matlab2LTspice:InvalidParameterNames', ...
            'The Variable column must contain character vectors or strings.');
    end

    names = cellstr(parameters.Variable);
    for parameterIndex = 1:numel(names)
        if isempty(regexp(names{parameterIndex}, '^[A-Za-z_][A-Za-z0-9_]*$', 'once'))
            error('Matlab2LTspice:InvalidParameterName', ...
                'Invalid LTspice parameter name: "%s".', names{parameterIndex});
        end
    end
    if numel(unique(lower(string(names)))) ~= numel(names)
        error('Matlab2LTspice:DuplicateParameters', ...
            'The Variable column contains duplicate parameter names.');
    end
end

function values = parameterValuesToText(valueInput)
    if iscell(valueInput) && isscalar(valueInput)
        valueInput = valueInput{1};
    end
    if isnumeric(valueInput) && isvector(valueInput) && ...
            ~isempty(valueInput) && all(isfinite(valueInput(:)))
        values = arrayfun(@(item) sprintf('%.15g', item), ...
            valueInput(:)', 'UniformOutput', false);
    elseif islogical(valueInput) && isvector(valueInput) && ~isempty(valueInput)
        values = arrayfun(@(item) sprintf('%d', item), ...
            valueInput(:)', 'UniformOutput', false);
    elseif isstring(valueInput) && isvector(valueInput) && ...
            ~isempty(valueInput) && all(~ismissing(valueInput(:)))
        if isscalar(valueInput)
            valueText = char(valueInput);
            if numel(valueText) >= 2 && valueText(1) == '[' && ...
                    valueText(end) == ']'
                values = regexp(strtrim(valueText(2:end - 1)), '\s+', 'split');
            else
                values = {valueText};
            end
        else
            values = cellstr(valueInput(:)');
        end
    elseif ischar(valueInput) && isrow(valueInput)
        valueText = strtrim(valueInput);
        if isempty(valueText)
            values = {};
        elseif valueText(1) == '[' && valueText(end) == ']'
            values = regexp(strtrim(valueText(2:end - 1)), '\s+', 'split');
        else
            values = {valueText};
        end
    else
        error('Matlab2LTspice:InvalidParameterValue', ...
            ['Each Value must be a nonempty numeric/logical vector, a string ' ...
             'vector, or a scalar LTspice value or bracketed value list.']);
    end
    for valueIndex = 1:numel(values)
        value = values{valueIndex};
        if isempty(strtrim(value)) || any(value == newline) || any(value == char(13))
            error('Matlab2LTspice:InvalidParameterValue', ...
                'Parameter values must be nonempty and cannot contain line breaks.');
        end
        if numel(values) > 1 && any(isspace(value))
            error('Matlab2LTspice:InvalidParameterValue', ...
                'Each value in a stepped parameter must be one LTspice token.');
        end
    end
    if isempty(values)
        error('Matlab2LTspice:InvalidParameterValue', ...
            'Parameter values cannot be empty.');
    end
end

function [netlist, found] = replaceParameter(netlist, variable, values)
    [lineBreakStarts, lineBreakEnds] = regexp(netlist, '\r\n|\n|\r', 'start', 'end');
    lineStarts = [1 lineBreakEnds + 1];
    lineEnds = [lineBreakStarts - 1 numel(netlist)];
    found = false;
    matchCount = 0;

    for lineIndex = 1:numel(lineStarts)
        if lineStarts(lineIndex) > lineEnds(lineIndex)
            continue;
        end
        line = netlist(lineStarts(lineIndex):lineEnds(lineIndex));
        commentStart = regexp(line, ';', 'once');
        if ~isempty(commentStart)
            line = line(1:commentStart - 1);
        end
        if ~isempty(regexpi(line, '^\s*\.param(?:\s|$)', 'once'))
            pattern = ['(?i)(?<![A-Za-z0-9_])' ...
                regexptranslate('escape', variable) ...
                '(?![A-Za-z0-9_])\s*=\s*'];
            matches = regexp(line, pattern, 'start');
            matchCount = matchCount + numel(matches);
        elseif ~isempty(regexpi(line, '^\s*\.step\s+param(?:\s|$)', 'once'))
            pattern = ['(?i)^\s*\.step\s+param\s+' ...
                regexptranslate('escape', variable) ...
                '(?=\s|$)'];
            matchCount = matchCount + ~isempty(regexp(line, pattern, 'once'));
        end
    end
    if matchCount > 1
        error('Matlab2LTspice:DuplicateNetlistParameter', ...
            'Parameter "%s" is defined more than once in the netlist.', variable);
    end

    for lineIndex = 1:numel(lineStarts)
        if lineStarts(lineIndex) > lineEnds(lineIndex)
            continue;
        end
        line = netlist(lineStarts(lineIndex):lineEnds(lineIndex));
        directiveType = '';
        if ~isempty(regexpi(line, '^\s*\.param(?:\s|$)', 'once'))
            directiveType = 'param';
        elseif ~isempty(regexpi(line, '^\s*\.step\s+param(?:\s|$)', 'once'))
            directiveType = 'step';
        else
            continue;
        end

        commentStart = regexp(line, ';', 'once');
        if isempty(commentStart)
            directive = line;
        else
            directive = line(1:commentStart - 1);
        end
        if strcmp(directiveType, 'param')
            pattern = ['(?i)(?<![A-Za-z0-9_])' ...
                regexptranslate('escape', variable) ...
                '(?![A-Za-z0-9_])\s*=\s*'];
            [assignmentStarts, assignmentEnds] = regexp( ...
                directive, pattern, 'start', 'end');
            if isempty(assignmentStarts)
                continue;
            end
            if numel(assignmentStarts) > 1
                error('Matlab2LTspice:DuplicateNetlistParameter', ...
                    'Parameter "%s" is defined more than once in the netlist.', variable);
            end
            [valueStart, valueEnd] = findParamValueBounds( ...
                directive, assignmentEnds(1) + 1, variable);
            assignmentStart = assignmentStarts(1);

            if numel(values) == 1
                updatedDirective = [directive(1:valueStart - 1), ...
                    values{1}, directive(valueEnd + 1:end)];
                updatedLine = [updatedDirective, line(numel(directive) + 1:end)];
            else
                remainingDirective = [directive(1:assignmentStart - 1), ...
                    directive(valueEnd + 1:end)];
                remainingDirective = regexprep(remainingDirective, ...
                    '(\.param)\s+', '$1 ', 'ignorecase');
                remainingAssignments = regexp(remainingDirective, ...
                    '(?i)(?<![A-Za-z0-9_])[A-Za-z_][A-Za-z0-9_]*\s*=', 'match');
                stepDirective = sprintf('.step param %s list %s', ...
                    variable, strjoin(values, ' '));
                leadingWhitespace = regexp(line, '^\s*', 'match', 'once');
                stepLine = [leadingWhitespace stepDirective];

                if isempty(remainingAssignments)
                    updatedLine = [leadingWhitespace stepDirective, ...
                        line(numel(directive) + 1:end)];
                else
                    updatedLine = [remainingDirective, ...
                        line(numel(directive) + 1:end)];
                    if lineIndex <= numel(lineBreakStarts)
                        lineEnding = netlist(lineBreakStarts(lineIndex):lineBreakEnds(lineIndex));
                    elseif ~isempty(lineBreakStarts)
                        lineEnding = netlist(lineBreakStarts(end):lineBreakEnds(end));
                    else
                        lineEnding = newline;
                    end
                    updatedLine = [updatedLine lineEnding stepLine];
                end
            end
        else
            pattern = ['(?i)^\s*\.step\s+param\s+' ...
                regexptranslate('escape', variable) ...
                '(?=\s|$)'];
            stepStart = regexp(directive, pattern, 'start', 'once');
            if isempty(stepStart)
                continue;
            end
            if numel(values) > 1
                listMarker = regexp(directive, '(?i)list\s+', 'start', 'once');
                if isempty(listMarker)
                    error('Matlab2LTspice:UnsupportedStepDirective', ...
                        ['Parameter "%s" uses a .step form other than "list"; ' ...
                         'it cannot be safely converted to a list.'], variable);
                end
                firstValue = regexp( ...
                    directive(listMarker + numel('list'):end), '\S', 'start', 'once');
                listStart = listMarker + numel('list') + firstValue - 1;
                listEnd = find(~isspace(directive), 1, 'last');
                updatedDirective = [directive(1:listStart - 1), ...
                    strjoin(values, ' '), directive(listEnd + 1:end)];
            else
                leadingWhitespace = regexp(line, '^\s*', 'match', 'once');
                updatedDirective = sprintf('.param %s = %s', variable, values{1});
                updatedDirective = [leadingWhitespace updatedDirective];
            end
            updatedLine = [updatedDirective, line(numel(directive) + 1:end)];
        end
        netlist = [netlist(1:lineStarts(lineIndex) - 1), updatedLine, ...
            netlist(lineEnds(lineIndex) + 1:end)];
        found = true;
        return;
    end
end

function [valueStart, valueEnd] = findParamValueBounds(directive, valueStart, variable)
    while valueStart <= numel(directive) && isspace(directive(valueStart))
        valueStart = valueStart + 1;
    end
    if valueStart > numel(directive)
        error('Matlab2LTspice:MissingNetlistValue', ...
            'Parameter "%s" has no value in the netlist.', variable);
    end

    if directive(valueStart) == '{'
        depth = 0;
        valueEnd = [];
        for characterIndex = valueStart:numel(directive)
            if directive(characterIndex) == '{'
                depth = depth + 1;
            elseif directive(characterIndex) == '}'
                depth = depth - 1;
                if depth == 0
                    valueEnd = characterIndex;
                    break;
                end
            end
        end
        if isempty(valueEnd)
            error('Matlab2LTspice:InvalidNetlistValue', ...
                'Parameter "%s" has an unterminated expression.', variable);
        end
    else
        whitespace = regexp(directive(valueStart:end), '\s', 'once');
        if isempty(whitespace)
            valueEnd = numel(directive);
        else
            valueEnd = valueStart + whitespace - 2;
        end
    end
end

function writeNetlist(netlistFile, netlist)
    fileId = fopen(netlistFile, 'w');
    if fileId == -1
        error('Matlab2LTspice:WriteFailed', ...
            'Could not open netlist "%s" for writing.', netlistFile);
    end
    fileCleanup = onCleanup(@() fclose(fileId));
    written = fwrite(fileId, netlist, 'char');
    if written ~= numel(netlist)
        error('Matlab2LTspice:WriteFailed', ...
            'Could not write the complete netlist to "%s".', netlistFile);
    end
end

function executable = findLTspiceExecutable()
    executable = getenv('LTSPICE_EXECUTABLE');
    if ~isempty(executable)
        if exist(executable, 'file') == 2
            return;
        end
        error('Matlab2LTspice:InvalidLTspiceExecutable', ...
            'LTSPICE_EXECUTABLE does not point to a file: "%s".', executable);
    end

    programFiles = getenv('ProgramFiles');
    programFilesX86 = getenv('ProgramFiles(x86)');
    localAppData = getenv('LOCALAPPDATA');
    candidates = {
        fullfile(localAppData, 'Programs', 'ADI', 'LTspice', 'LTspice.exe')
        fullfile(programFiles, 'ADI', 'LTspice', 'LTspice.exe')
        fullfile(programFiles, 'LTC', 'LTspiceXVII', 'XVIIx64.exe')
        fullfile(programFilesX86, 'LTC', 'LTspiceXVII', 'XVIIx64.exe')
    };

    executable = '';
    for candidateIndex = 1:numel(candidates)
        if ~isempty(candidates{candidateIndex}) && ...
                exist(candidates{candidateIndex}, 'file') == 2
            executable = candidates{candidateIndex};
            return;
        end
    end
end
