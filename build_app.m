%% ====================================================================
%% 太阳辐射计算器 - 独立应用程序部署方案
%% ====================================================================

%% 方案一：MATLAB Compiler 部署脚本
function build_app()
    fprintf('🚀 开始部署太阳辐射计算器独立应用程序...\n');
    
    %% 1. 检查MATLAB Compiler工具箱
    if ~license('test', 'Compiler')
        error('❌ 需要MATLAB Compiler工具箱才能创建独立应用程序');
    end
    
    %% 2. 设置编译参数
    main_file = 'SolarRadiationCalculator_Complete.m';
    
    % 检查主文件是否存在
    if ~exist(main_file, 'file')
        error('❌ 找不到主文件: %s', main_file);
    end
    
    % 依赖文件列表
    dependency_files = {
        'calculate_radiation_pro.m';
        'calculate_shadow_duration.m'; 
        'calculate_sun_position_North.m';
        'calculate_sun_position_South.m'
    };
    
    % 检查依赖文件
    missing_files = {};
    for i = 1:length(dependency_files)
        if ~exist(dependency_files{i}, 'file')
            missing_files{end+1} = dependency_files{i};
        end
    end
    
    if ~isempty(missing_files)
        fprintf('⚠️  警告：以下依赖文件缺失：\n');
        for i = 1:length(missing_files)
            fprintf('   - %s\n', missing_files{i});
        end
        fprintf('请确保所有文件在当前目录中\n');
    end
    
    %% 3. 创建编译选项
    try
        % 使用新版本MATLAB Compiler语法
        opts = compiler.build.StandaloneApplicationOptions(main_file);
        
        % 设置应用程序信息
        opts.AppName = 'SolarRadiationCalculator';
        opts.AppVersion = '3.0';
        opts.AppDescription = '太阳辐射计算器 - 地形分析专业版';
        opts.AppAuthor = 'Solar Analysis Team';
        opts.AppEmail = 'support@solaranalysis.com';
        
        % 添加依赖文件
        for i = 1:length(dependency_files)
            if exist(dependency_files{i}, 'file')
                addFiles(opts, dependency_files{i});
            end
        end
        
        % 设置输出目录
        output_dir = fullfile(pwd, 'SolarCalculator_Standalone');
        if ~exist(output_dir, 'dir')
            mkdir(output_dir);
        end
        opts.OutputDir = output_dir;
        
        % 添加图标（如果存在）
        icon_file = 'solar_icon.ico';
        if exist(icon_file, 'file')
            opts.AppIcon = icon_file;
        end
        
        fprintf('📦 开始编译应用程序...\n');
        fprintf('   主文件: %s\n', main_file);
        fprintf('   依赖文件: %d个\n', length(dependency_files));
        fprintf('   输出目录: %s\n', output_dir);
        
        %% 4. 执行编译
        results = compiler.build.standaloneApplication(opts);
        
        fprintf('✅ 应用程序编译成功！\n');
        fprintf('📁 输出位置: %s\n', results.Files{1});
        
        %% 5. 创建安装脚本
        create_installer_script(output_dir);
        
        %% 6. 创建用户指南
        create_user_guide(output_dir);
        
        fprintf('\n🎉 部署完成！用户现在可以:\n');
        fprintf('   1. 双击 .exe 文件直接运行程序\n');
        fprintf('   2. 或运行安装脚本进行系统安装\n');
        fprintf('   3. 查看用户指南了解使用方法\n');
        
    catch ME
        fprintf('❌ 编译失败: %s\n', ME.message);
        
        % 尝试使用旧版本语法
        fprintf('🔄 尝试使用旧版本编译方法...\n');
        try
            % 旧版本MATLAB Compiler语法
            mcc_cmd = sprintf('mcc -m %s', main_file);
            for i = 1:length(dependency_files)
                if exist(dependency_files{i}, 'file')
                    mcc_cmd = sprintf('%s -a %s', mcc_cmd, dependency_files{i});
                end
            end
            
            fprintf('执行命令: %s\n', mcc_cmd);
            eval(mcc_cmd);
            
            fprintf('✅ 使用旧版本语法编译成功！\n');
        catch ME2
            fprintf('❌ 旧版本编译也失败: %s\n', ME2.message);
            error('编译失败，请检查MATLAB版本和工具箱');
        end
    end
end

%% 创建Windows安装脚本
function create_installer_script(output_dir)
    installer_file = fullfile(output_dir, 'install_solar_calculator.bat');
    
    fid = fopen(installer_file, 'w');
    if fid == -1
        warning('无法创建安装脚本');
        return;
    end
    
    fprintf(fid, '@echo off\n');
    fprintf(fid, 'echo ========================================\n');
    fprintf(fid, 'echo 太阳辐射计算器 v3.0 安装程序\n');
    fprintf(fid, 'echo ========================================\n');
    fprintf(fid, 'echo.\n');
    fprintf(fid, 'echo 正在安装太阳辐射计算器...\n');
    fprintf(fid, 'echo.\n');
    fprintf(fid, '\n');
    fprintf(fid, 'REM 创建程序目录\n');
    fprintf(fid, 'set INSTALL_DIR=%%ProgramFiles%%\\SolarRadiationCalculator\n');
    fprintf(fid, 'if not exist "%%INSTALL_DIR%%" mkdir "%%INSTALL_DIR%%"\n');
    fprintf(fid, '\n');
    fprintf(fid, 'REM 复制程序文件\n');
    fprintf(fid, 'copy "SolarRadiationCalculator.exe" "%%INSTALL_DIR%%\\" > nul\n');
    fprintf(fid, 'copy "*.dll" "%%INSTALL_DIR%%\\" > nul 2>&1\n');
    fprintf(fid, 'copy "*.ctf" "%%INSTALL_DIR%%\\" > nul 2>&1\n');
    fprintf(fid, '\n');
    fprintf(fid, 'REM 创建桌面快捷方式\n');
    fprintf(fid, 'set DESKTOP=%%USERPROFILE%%\\Desktop\n');
    fprintf(fid, 'echo Set oWS = WScript.CreateObject("WScript.Shell") > CreateShortcut.vbs\n');
    fprintf(fid, 'echo sLinkFile = "%%DESKTOP%%\\太阳辐射计算器.lnk" >> CreateShortcut.vbs\n');
    fprintf(fid, 'echo Set oLink = oWS.CreateShortcut(sLinkFile) >> CreateShortcut.vbs\n');
    fprintf(fid, 'echo oLink.TargetPath = "%%INSTALL_DIR%%\\SolarRadiationCalculator.exe" >> CreateShortcut.vbs\n');
    fprintf(fid, 'echo oLink.WorkingDirectory = "%%INSTALL_DIR%%" >> CreateShortcut.vbs\n');
    fprintf(fid, 'echo oLink.Description = "太阳辐射计算器 v3.0" >> CreateShortcut.vbs\n');
    fprintf(fid, 'echo oLink.Save >> CreateShortcut.vbs\n');
    fprintf(fid, 'cscript CreateShortcut.vbs > nul\n');
    fprintf(fid, 'del CreateShortcut.vbs\n');
    fprintf(fid, '\n');
    fprintf(fid, 'echo ✅ 安装完成！\n');
    fprintf(fid, 'echo.\n');
    fprintf(fid, 'echo 桌面快捷方式已创建\n');
    fprintf(fid, 'echo 程序安装路径: %%INSTALL_DIR%%\n');
    fprintf(fid, 'echo.\n');
    fprintf(fid, 'pause\n');
    
    fclose(fid);
    fprintf('📝 安装脚本已创建: %s\n', installer_file);
end

%% 创建用户指南
function create_user_guide(output_dir)
    guide_file = fullfile(output_dir, '用户指南.txt');
    
    fid = fopen(guide_file, 'w', 'n', 'UTF-8');
    if fid == -1
        warning('无法创建用户指南');
        return;
    end
    
    fprintf(fid, '===============================================\n');
    fprintf(fid, '太阳辐射计算器 v3.0 - 用户指南\n');
    fprintf(fid, '===============================================\n\n');
    
    fprintf(fid, '【系统要求】\n');
    fprintf(fid, '• Windows 7/8/10/11 (64位)\n');
    fprintf(fid, '• 内存: 至少 4GB RAM\n');
    fprintf(fid, '• 硬盘空间: 至少 2GB 可用空间\n');
    fprintf(fid, '• 如果没有安装MATLAB，将自动安装MATLAB Runtime\n\n');
    
    fprintf(fid, '【安装方法】\n');
    fprintf(fid, '方法1: 直接运行\n');
    fprintf(fid, '  - 双击 SolarRadiationCalculator.exe 直接运行\n\n');
    fprintf(fid, '方法2: 系统安装\n');
    fprintf(fid, '  - 右键点击 install_solar_calculator.bat\n');
    fprintf(fid, '  - 选择"以管理员身份运行"\n');
    fprintf(fid, '  - 按提示完成安装\n');
    fprintf(fid, '  - 安装后可在桌面找到快捷方式\n\n');
    
    fprintf(fid, '【功能模块】\n');
    fprintf(fid, '1. 太阳运动轨迹计算\n');
    fprintf(fid, '   • 计算指定地点的全年太阳运动轨迹\n');
    fprintf(fid, '   • 导出太阳位置数据供后续分析使用\n\n');
    
    fprintf(fid, '2. 地表太阳辐射计算\n');
    fprintf(fid, '   • 基于DEM数据计算地形太阳辐射\n');
    fprintf(fid, '   • 支持云量数据修正\n');
    fprintf(fid, '   • 生成详细的辐射分布图\n\n');
    
    fprintf(fid, '3. 地形阴影时长分析\n');
    fprintf(fid, '   • 计算地形遮蔽造成的阴影时长\n');
    fprintf(fid, '   • 分析不同坡向的光照条件\n\n');
    
    fprintf(fid, '【输入数据格式】\n');
    fprintf(fid, '• DEM文件: GeoTIFF格式 (.tif)\n');
    fprintf(fid, '• 太阳位置: 文本文件，包含高度角和方位角\n');
    fprintf(fid, '• 云量数据: CSV文件，包含日期和云量百分比\n\n');
    
    fprintf(fid, '【使用流程】\n');
    fprintf(fid, '1. 启动程序\n');
    fprintf(fid, '2. 根据需要选择功能模块\n');
    fprintf(fid, '3. 设置计算参数\n');
    fprintf(fid, '4. 选择输入文件和输出目录\n');
    fprintf(fid, '5. 开始计算\n');
    fprintf(fid, '6. 查看结果\n\n');
    
    fprintf(fid, '【技术支持】\n');
    fprintf(fid, '如有问题，请联系技术支持:\n');
    fprintf(fid, 'Email: support@solaranalysis.com\n');
    fprintf(fid, '版本: v3.0\n');
    fprintf(fid, '更新日期: %s\n', datestr(now, 'yyyy-mm-dd'));
    
    fclose(fid);
    fprintf('📖 用户指南已创建: %s\n', guide_file);
end

%% 检查编译环境
function check_compile_environment()
    fprintf('🔍 检查编译环境...\n');
    
    % 检查MATLAB版本
    matlab_ver = version;
    fprintf('   MATLAB版本: %s\n', matlab_ver);
    
    % 检查工具箱
    if license('test', 'Compiler')
        fprintf('   ✅ MATLAB Compiler: 可用\n');
    else
        fprintf('   ❌ MATLAB Compiler: 不可用\n');
    end
    
    if license('test', 'Image_Toolbox')
        fprintf('   ✅ Image Processing Toolbox: 可用\n');
    else
        fprintf('   ⚠️  Image Processing Toolbox: 不可用（可能影响GeoTIFF读取）\n');
    end
    
    if license('test', 'Map_Toolbox')
        fprintf('   ✅ Mapping Toolbox: 可用\n');
    else
        fprintf('   ⚠️  Mapping Toolbox: 不可用（可能影响地理数据处理）\n');
    end
    
    % 检查操作系统
    if ispc
        fprintf('   ✅ 操作系统: Windows\n');
    elseif ismac
        fprintf('   ✅ 操作系统: macOS\n');
    else
        fprintf('   ✅ 操作系统: Linux\n');
    end
    
    fprintf('🔍 环境检查完成\n\n');
end

%% 主部署函数
function main()
    fprintf('\n');
    fprintf('🌞 ============================================\n');
    fprintf('    太阳辐射计算器 - 独立应用程序部署工具\n');
    fprintf('============================================ 🌞\n\n');
    
    % 检查环境
    check_compile_environment();
    
    % 开始部署
    try
        deploy_solar_calculator();
        
        fprintf('\n🎊 部署成功完成！\n');
        fprintf('现在你可以将生成的文件夹分发给用户，\n');
        fprintf('用户无需安装MATLAB即可运行程序。\n\n');
        
    catch ME
        fprintf('\n❌ 部署失败: %s\n', ME.message);
        fprintf('\n💡 解决建议:\n');
        fprintf('1. 确保安装了MATLAB Compiler工具箱\n');
        fprintf('2. 检查所有依赖文件是否存在\n');
        fprintf('3. 尝试在MATLAB命令窗口手动执行mcc命令\n');
        fprintf('4. 如果问题持续，考虑使用其他部署方案\n\n');
    end
end


