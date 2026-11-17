function [netlist, netlistFile] = Matlab2LTspice(filename)
%MATLAB2LTSPICE Read an LTspice netlist, simulating its schematic if needed.
%   NETLIST = MATLAB2LTSPICE(FILENAME) reads the .net file associated with
%   FILENAME, which may be an LTspice .asc schematic or .net netlist.
%   If the .net file does not exist, the user is asked whether to run the
%   schematic in LTspice. Choosing No (or closing the prompt) returns an
%   empty NETLIST and NETLISTFILE.
%
%   [NETLIST, NETLISTFILE] also returns the path of the netlist read.
%   Set the LTSPICE_EXECUTABLE environment variable to override executable
%   discovery when LTspice is installed in a non-standard location.

    narginchk(1, 1);
    if ~(ischar(filename) || (isstring(filename) && isscalar(filename)))
        error('Matlab2LTspice:InvalidFilename', ...
            'Filename must be a character vector or scalar string.');
    end
    filename = char(filename);
    if isempty(filename)
        error('Matlab2LTspice:InvalidFilename', 'Filename cannot be empty.');
    end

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
        netlist = fileread(netlistFile);
    catch exception
        error('Matlab2LTspice:ReadFailed', ...
            'Could not read netlist "%s": %s', netlistFile, exception.message);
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
