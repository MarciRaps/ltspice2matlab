function [rawSignals, simInfo] = runLTspiceSimulation(filePath, filename, parameters, varargin)
%RUNLTSPICESIMULATION Run an LTspice netlist and return its waveforms as a table.
%   [SIGNALS, INFO] = RUNLTSPICESIMULATION(FOLDER, NAME, PARAMETERS) runs
%   NAME.net in batch mode, imports NAME.raw, and assigns each sample to the
%   step reported in NAME.log. PARAMETERS is an optional table accepted by
%   Matlab2LTspice. Additional arguments are passed to LTspice2Matlab.
%
%   SIGNALS is a tall table with one row per sample. It contains a Step
%   column, the logged step parameter values, the independent variable
%   (Time for transient simulations), and one column per selected waveform.
    executable = findLTspiceExecutable();

    narginchk(2, inf);
    if nargin < 3
        parameters = [];
    end
    validateTextInput(filePath, 'filePath');
    validateTextInput(filename, 'filename');

    filePath = char(filePath);
    filename = char(filename);
    [filenameFolder, baseName, extension] = fileparts(filename);
    if isempty(filePath)
        filePath = filenameFolder;
    end
    if isempty(filePath)
        filePath = pwd;
    end
    if ~isempty(extension) && ~any(strcmpi(extension, {'.asc', '.net'}))
        error('runLTspiceSimulation:UnsupportedFileType', ...
            'Filename must identify an LTspice .asc or .net file.');
    end
    if isempty(baseName)
        error('runLTspiceSimulation:InvalidFilename', 'Filename cannot be empty.');
    end

    netfile = fullfile(filePath, [baseName '.net']);
    logfile = fullfile(filePath, [baseName '.log']);
    rawfile = fullfile(filePath, [baseName '.raw']);
    ascfile = fullfile(filePath, [baseName '.asc']);

    if ~isfile(netfile)
        command = sprintf('"%s" -b "%s"', executable, ascfile);
        [status, output] = system(command);
        if status ~= 0
            error('runLTspiceSimulation:SimulationFailed', ...
                'LTspice failed to simulate "%s". Output: %s', ...
                netfile, strtrim(output));
        end

         if ~isfile(netfile)
             error('runLTspiceSimulation:SimulationOutputMissing', ...
                 'LTspice did not create "%s".', rawfile);
         end
    end

    functionsPathCleanup = addFunctionsPath(); %#ok<NASGU>
    if ~isempty(parameters)
        [updatedNetlist, updatedNetlistFile] = Matlab2LTspice(netfile, parameters);
        if isempty(updatedNetlist)
            error('runLTspiceSimulation:ParameterUpdateCancelled', ...
                'The requested LTspice parameter update was not completed.');
        end
        netfile = updatedNetlistFile;
    end

    if isfile(logfile)
        delete(logfile);
    end
    if isfile(rawfile)
        delete(rawfile);
    end

    fprintf('Starting LTspice simulation: %s\n', netfile);
    command = sprintf('"%s" -b "%s"', executable, netfile);
    [status, output] = system(command);
    if status ~= 0
        error('runLTspiceSimulation:SimulationFailed', ...
            'LTspice failed to simulate "%s". Output: %s', ...
            netfile, strtrim(output));
    end
    if ~isfile(logfile) || ~isfile(rawfile)
        error('runLTspiceSimulation:OutputNotCreated', ...
            'LTspice finished without creating both expected files: "%s" and "%s".', ...
            logfile, rawfile);
    end
    fprintf('LTspice simulation finished.\n');

    rawData = LTspice2Matlab(rawfile, varargin{:});
    stepInfo = parseStepLog(logfile, rawData.num_steps);
    rawSignals = makeSignalTable(rawData, stepInfo);
    format long g

    simInfo = struct( ...
        'netlistFile', netfile, ...
        'logFile', logfile, ...
        'rawFile', rawfile, ...
        'plotName', rawData.plotname, ...
        'numSteps', rawData.num_steps, ...
        'numVariables', rawData.num_variables, ...
        'numDataPoints', rawData.num_data_pnts, ...
        'conversionNotes', rawData.conversion_notes, ...
        'stepInfo', stepInfo);
    clear functionsPathCleanup;
end

function validateTextInput(value, argumentName)
    if ~(ischar(value) || (isstring(value) && isscalar(value)))
        error('runLTspiceSimulation:InvalidInput', ...
            '%s must be a character vector or scalar string.', argumentName);
    end
end

function cleanup = addFunctionsPath()
    functionsPath = fullfile(fileparts(mfilename('fullpath')), 'Functions');
    existingPaths = strsplit(path, pathsep);
    if any(strcmpi(existingPaths, functionsPath))
        cleanup = [];
        return;
    end
    addpath(functionsPath);
    cleanup = onCleanup(@() rmpath(functionsPath));
end

function executable = findLTspiceExecutable()
    executable = getenv('LTSPICE_EXECUTABLE');
    if ~isempty(executable)
        if isfile(executable)
            return;
        end
        error('runLTspiceSimulation:InvalidLTspiceExecutable', ...
            'LTSPICE_EXECUTABLE does not point to a file: "%s".', executable);
    end

    localAppData = getenv('LOCALAPPDATA');
    programFiles = getenv('ProgramFiles');
    programFilesX86 = getenv('ProgramFiles(x86)');
    candidates = {
        fullfile(localAppData, 'Programs', 'ADI', 'LTspice', 'LTspice.exe')
        fullfile(programFiles, 'ADI', 'LTspice', 'LTspice.exe')
        fullfile(programFiles, 'LTC', 'LTspiceXVII', 'XVIIx64.exe')
        fullfile(programFilesX86, 'LTC', 'LTspiceXVII', 'XVIIx64.exe')
    };
    for candidateIndex = 1:numel(candidates)
        if isfile(candidates{candidateIndex})
            executable = candidates{candidateIndex};
            return;
        end
    end
    error('runLTspiceSimulation:LTspiceNotFound', ...
        ['LTspice could not be found. Install LTspice or set the ' ...
         'LTSPICE_EXECUTABLE environment variable to its executable path.']);
end

function stepInfo = parseStepLog(logfile, expectedSteps)
    try
        logContent = fileread(logfile);
    catch exception
        error('runLTspiceSimulation:LogReadFailed', ...
            'Could not read log file "%s": %s', logfile, exception.message);
    end

    stepLines = regexp(logContent, '(?im)^\s*\.step\s+([^\r\n]+)', 'tokens');
    if isempty(stepLines)
        if expectedSteps ~= 1
            error('runLTspiceSimulation:StepCountMismatch', ...
                'The RAW file contains %d steps, but no step records were found in "%s".', ...
                expectedSteps, logfile);
        end
        stepInfo = table(1, 'VariableNames', {'Step'});
        stepInfo.Properties.VariableDescriptions = {''};
        return;
    end
    if numel(stepLines) ~= expectedSteps
        error('runLTspiceSimulation:StepCountMismatch', ...
            'The RAW file contains %d steps, but the log contains %d step records.', ...
            expectedSteps, numel(stepLines));
    end

    parameterNames = {};
    parameterValues = cell(expectedSteps, 0);
    for stepIndex = 1:expectedSteps
        assignments = regexp(stepLines{stepIndex}{1}, ...
            '([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([^\s,]+)', 'tokens');
        if isempty(assignments)
            error('runLTspiceSimulation:InvalidStepLog', ...
                'Could not parse step %d from "%s".', stepIndex, logfile);
        end

        names = cellfun(@(item) item{1}, assignments, 'UniformOutput', false);
        values = cellfun(@(item) item{2}, assignments, 'UniformOutput', false);
        if stepIndex == 1
            parameterNames = names;
            parameterValues = cell(expectedSteps, numel(parameterNames));
        elseif numel(names) ~= numel(parameterNames) || ...
                ~all(ismember(lower(string(parameterNames)), lower(string(names))))
            error('runLTspiceSimulation:InconsistentStepLog', ...
                'Step %d does not contain the same parameters as the first step.', stepIndex);
        end

        for parameterIndex = 1:numel(parameterNames)
            valueIndex = find(strcmpi(names, parameterNames{parameterIndex}), 1);
            if isempty(valueIndex)
                error('runLTspiceSimulation:InconsistentStepLog', ...
                    'Parameter "%s" is missing from step %d.', ...
                    parameterNames{parameterIndex}, stepIndex);
            end
            parameterValues{stepIndex, parameterIndex} = values{valueIndex};
        end
    end

    columnNames = strcat('Step_', matlab.lang.makeValidName(parameterNames));
    columnNames = matlab.lang.makeUniqueStrings( ...
        columnNames, {'Step'}, namelengthmax);
    stepInfo = table((1:expectedSteps)', 'VariableNames', {'Step'});
    descriptions = {''};
    for parameterIndex = 1:numel(parameterNames)
        numericValues = cellfun(@str2double, parameterValues(:, parameterIndex));
        if all(isfinite(numericValues))
            stepInfo.(columnNames{parameterIndex}) = numericValues;
        else
            stepInfo.(columnNames{parameterIndex}) = ...
                string(parameterValues(:, parameterIndex));
        end
        descriptions{end + 1} = parameterNames{parameterIndex}; %#ok<AGROW>
    end
    stepInfo.Properties.VariableDescriptions = descriptions;
end

function signals = makeSignalTable(rawData, stepInfo)
    if isfield(rawData, 'time_vect')
        independentName = 'Time';
        independentData = rawData.time_vect;
    elseif isfield(rawData, 'freq_vect')
        independentName = 'Frequency';
        independentData = rawData.freq_vect;
    elseif isfield(rawData, 'source_vect')
        independentName = 'Source';
        independentData = rawData.source_vect;
    else
        error('runLTspiceSimulation:UnsupportedSimulationType', ...
            'The RAW file does not contain a supported independent variable.');
    end
    if isempty(rawData.variable_mat) || isempty(rawData.selected_vars)
        error('runLTspiceSimulation:NoWaveformsLoaded', ...
            'No waveform variables were loaded from the RAW file.');
    end

    originalNames = rawData.variable_name_list(rawData.selected_vars);
    if size(rawData.variable_mat, 1) ~= numel(originalNames)
        error('runLTspiceSimulation:InvalidRawData', ...
            'The waveform names do not match the data matrix.');
    end
    signalNames = matlab.lang.makeValidName(originalNames);
    reservedNames = [{'Step', independentName}, stepInfo.Properties.VariableNames];
    signalNames = matlab.lang.makeUniqueStrings( ...
        signalNames, reservedNames, namelengthmax);

    numberOfSteps = rawData.num_steps;
    if height(stepInfo) ~= numberOfSteps
        error('runLTspiceSimulation:StepCountMismatch', ...
            'Step metadata and waveform data contain different numbers of steps.');
    end

    if numberOfSteps > 1 && ndims(rawData.variable_mat) >= 3 && ...
            size(rawData.variable_mat, 3) == numberOfSteps
        pointCounts = size(rawData.variable_mat, 2);
        stepStarts = [];
    else
        flatValues = reshape(rawData.variable_mat, size(rawData.variable_mat, 1), []);
        flatIndependent = reshape(independentData, 1, []);
        if size(flatValues, 2) ~= numel(flatIndependent)
            error('runLTspiceSimulation:InvalidRawData', ...
                'The independent variable and waveform data have different lengths.');
        end
        if numberOfSteps > 1
            if isfield(rawData, 'step_start_indices')
                stepStarts = rawData.step_start_indices;
            else
                stepStarts = [1 find(diff(flatIndependent) < 0) + 1];
            end
            if numel(stepStarts) ~= numberOfSteps
                error('runLTspiceSimulation:StepBoundariesNotFound', ...
                    'Could not identify all %d step boundaries in the RAW data.', ...
                    numberOfSteps);
            end
        else
            stepStarts = 1;
        end
        pointCounts = [];
    end

    signals = table();
    for stepIndex = 1:numberOfSteps
        if ~isempty(pointCounts)
            stepValues = rawData.variable_mat(:, :, stepIndex);
            stepIndependent = independentData(stepIndex, :);
        else
            if stepIndex < numberOfSteps
                lastIndex = stepStarts(stepIndex + 1) - 1;
            else
                lastIndex = size(flatValues, 2);
            end
            firstIndex = stepStarts(stepIndex);
            stepValues = flatValues(:, firstIndex:lastIndex);
            stepIndependent = flatIndependent(firstIndex:lastIndex);
        end

        numberOfPoints = numel(stepIndependent);
        stepRows = repmat(stepInfo(stepIndex, :), numberOfPoints, 1);
        independentTable = table(stepIndependent(:), ...
            'VariableNames', {independentName});
        waveformTable = array2table(stepValues', 'VariableNames', signalNames);
        stepSignals = [stepRows independentTable waveformTable];
        if stepIndex == 1
            signals = stepSignals;
        else
            signals = [signals; stepSignals]; %#ok<AGROW>
        end
    end

    descriptions = [stepInfo.Properties.VariableDescriptions, ...
        {independentName}, originalNames];
    signals.Properties.VariableDescriptions = descriptions;
end
