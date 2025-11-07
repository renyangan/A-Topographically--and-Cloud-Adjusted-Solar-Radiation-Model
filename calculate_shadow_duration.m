function calculate_shadow_duration(dem_path, sunpos_file, output_dir, debug_mode)
% 计算地形阴影时长
% 输入参数:
%   dem_path: DEM文件路径
%   sunpos_file: 太阳位置数据文件（两列：高度角 方位角）
%   output_dir: 输出目录
%   debug_mode: 调试模式 (可选，默认为false)
%

% 设置调试模式
if nargin < 4
    debug_mode = false;
end

%% 1. 初始化和数据读取
% 创建输出目录（如果不存在）
if ~exist(output_dir, 'dir')
    mkdir(output_dir);
end

% 打开日志文件
log_file = fullfile(output_dir, 'shadow_duration_calculation.log');
log_fid = fopen(log_file, 'w');
if log_fid == -1
    warning('无法创建日志文件');
    log_fid = 1; % 使用标准输出
end

fprintf(log_fid, '====== 地形阴影时长计算日志 ======\n');
fprintf(log_fid, '计算时间: %s\n', datestr(now));
fprintf(log_fid, 'DEM文件: %s\n', dem_path);
fprintf(log_fid, '太阳位置文件: %s\n', sunpos_file);

% 读取DEM数据
try
    [dem, R] = geotiffread(dem_path);
    % 将DEM转换为double类型，避免整数计算问题
    dem = double(dem);
    
    % 处理无效值（通常DEM中用-32768或-9999表示）
    if any(dem(:) < -1000)
        nodata_mask = dem < -1000;
        fprintf(log_fid, '发现%d个无效值（总体的%.2f%%）\n', ...
            sum(nodata_mask(:)), 100*sum(nodata_mask(:))/numel(dem));
        dem(nodata_mask) = NaN;
    end
    
    [rows, cols] = size(dem);
    fprintf(log_fid, '成功读取DEM数据: %d×%d\n', rows, cols);
    fprintf('成功读取DEM数据: %d×%d\n', rows, cols);
catch ME
    error('读取DEM数据失败: %s', ME.message);
end

% 读取太阳位置数据
try
    % 尝试读取数据，跳过可能的标题行
    sun_data = dlmread(sunpos_file, '', 1, 0);
    alt_az = array2table(sun_data, 'VariableNames', {'Altitude', 'Azimuth'});
    fprintf(log_fid, '成功读取太阳位置数据: %d 条记录\n', height(alt_az));
    fprintf('成功读取太阳位置数据: %d 条记录\n', height(alt_az));
catch ME
    error('读取太阳位置数据失败: %s', ME.message);
end

% 检查太阳位置数据特征，确认方位角定义
max_alt_idx = find(alt_az.Altitude == max(alt_az.Altitude), 1);
max_alt = alt_az.Altitude(max_alt_idx);
corr_azi = alt_az.Azimuth(max_alt_idx);
fprintf(log_fid, '太阳最高点: 高度角=%.2f°, 方位角=%.2f°\n', max_alt, corr_azi);
fprintf('太阳最高点: 高度角=%.2f°, 方位角=%.2f°\n', max_alt, corr_azi);

% 确认太阳方位角定义（北半球中午太阳在南方，方位角应接近180°）
if (corr_azi < 150 || corr_azi > 210) && max_alt > 20
    warning(['太阳位置数据可能存在方位角定义问题！中午太阳方位角=%.2f°，应接近180°。', ...
             '请检查太阳位置数据定义是否正确。'], corr_azi);
    fprintf(log_fid, 'WARNING: 太阳位置数据可能存在方位角定义问题！中午太阳方位角=%.2f°\n', corr_azi);
end

fprintf(log_fid, '总时间步数: %d\n\n', height(alt_az));

% 仅保留太阳高度角大于0的记录
day_records = alt_az.Altitude > 0;
day_alt_az = alt_az(day_records, :);
fprintf('日照时间段总时间步数: %d\n', height(day_alt_az));
fprintf(log_fid, '日照时间段总时间步数: %d\n', height(day_alt_az));

% 使用固定的时间步长
time_interval = 0.5;  % 半小时
fprintf('固定时间步长: %.2f 小时\n', time_interval);
fprintf(log_fid, '估计时间步长: %.2f 小时\n', time_interval);

%% 2. 计算地形参数
fprintf('\n====== 地形参数计算 ======\n');
fprintf(log_fid, '\n====== 地形参数计算 ======\n');

% 处理地理参考信息
if isa(R, 'map.rasterref.GeographicCellsReference') || isa(R, 'map.rasterref.MapCellsReference')
    geo_ref = R;
    fprintf('使用输入的地理参考信息\n');
    fprintf(log_fid, '使用输入的地理参考信息\n');
else
    if isfield(R, 'ProjectedCRS')
        geo_ref = maprefcells(R.RefMatrix, size(dem));
        fprintf('创建投影坐标系参考 (MapCellsReference)\n');
        fprintf(log_fid, '创建投影坐标系参考 (MapCellsReference)\n');
    else
        geo_ref = georefcells(R.RefMatrix, size(dem));
        fprintf('创建地理坐标系参考 (GeographicCellsReference)\n');
        fprintf(log_fid, '创建地理坐标系参考 (GeographicCellsReference)\n');
    end
end

% 输出DEM基本信息
valid_dem = dem(~isnan(dem));
fprintf('DEM尺寸: %d行 × %d列\n', size(dem, 1), size(dem, 2));
fprintf('DEM高程范围: %.2f - %.2f 米\n', min(valid_dem), max(valid_dem));
fprintf(log_fid, 'DEM尺寸: %d行 × %d列\n', size(dem, 1), size(dem, 2));
fprintf(log_fid, 'DEM高程范围: %.2f - %.2f 米\n', min(valid_dem), max(valid_dem));

% 计算坡度和坡向 - 使用Horn方法
try
    % 从参考获取单元格大小
    if isa(geo_ref, 'map.rasterref.GeographicCellsReference')
        [lat_res, lon_res] = cellSize(geo_ref);
        cell_size_x = lon_res * 111320 * cos(deg2rad(mean(geo_ref.LatitudeLimits))); % 将度转换为米
        cell_size_y = lat_res * 111320; % 1度纬度约为111.32 km
    else
        [cell_size_x, cell_size_y] = cellSize(geo_ref);
    end
    
    % 使用Horn方法计算梯度（3x3窗口）
    [fx, fy] = gradient_horn(dem, cell_size_x, cell_size_y);
    
    % 计算坡度（度）
    slope = atand(sqrt(fx.^2 + fy.^2));
    
    % 计算坡向（度，0=北方，顺时针增加）
    aspect = mod(atan2d(-fx, -fy), 360);
    
    fprintf('Horn方法计算坡度和坡向成功\n');
    fprintf(log_fid, 'Horn方法计算坡度和坡向成功\n');
catch ME
    fprintf('Horn方法失败，尝试替代方法\n');
    fprintf(log_fid, 'Horn方法失败，尝试替代方法: %s\n', ME.message);
    
    try
        % 使用简单梯度方法
        [fx, fy] = gradient(dem);
        
        % 计算坡度（度）
        slope = atand(sqrt(fx.^2 + fy.^2));
        
        % 计算坡向（度，0=北方，顺时针增加）
        aspect = mod(atan2d(-fx, -fy), 360);
        
        fprintf('简单梯度方法计算坡度和坡向成功\n');
        fprintf(log_fid, '简单梯度方法计算坡度和坡向成功\n');
    catch ME2
        error('所有坡度坡向计算方法都失败: %s', ME2.message);
    end
end

% 确保坡向值在0-360范围内
aspect = mod(aspect, 360);

% 修正负值坡度
if any(slope(:) < 0)
    fprintf('修正负值坡度\n');
    fprintf(log_fid, '修正负值坡度\n');
    slope = abs(slope);
end

% 检查不现实的坡度值
if max(slope(:)) > 90
    fprintf('警告: 发现坡度值 > 90°（最大值: %.2f°）。限制为90°。\n', max(slope(:)));
    fprintf(log_fid, '警告: 发现坡度值 > 90°（最大值: %.2f°）。限制为90°。\n', max(slope(:)));
    slope(slope > 90) = 90;
end

% 输出地形统计信息
fprintf('坡度范围: %.2f° - %.2f°\n', min(slope(:)), max(slope(:)));
fprintf('坡向范围: %.2f° - %.2f°\n', min(aspect(:)), max(aspect(:)));

fprintf(log_fid, '坡度范围: %.2f° - %.2f°\n', min(slope(:)), max(slope(:)));
fprintf(log_fid, '坡向范围: %.2f° - %.2f°\n', min(aspect(:)), max(aspect(:)));

% 检查坡向分布
fprintf('\n检查坡向分布:\n');
fprintf(log_fid, '\n检查坡向分布:\n');

aspect_valid = aspect(~isnan(dem));
aspect_hist = histcounts(aspect_valid, 0:45:360);
aspect_range = {'北(337.5-22.5)', '东北(22.5-67.5)', '东(67.5-112.5)', ...
                '东南(112.5-157.5)', '南(157.5-202.5)', '西南(202.5-247.5)', ...
                '西(247.5-292.5)', '西北(292.5-337.5)'};

for i = 1:length(aspect_hist)
    percent = 100 * aspect_hist(i) / length(aspect_valid);
    fprintf('  %s: %d 像素 (%.2f%%)\n', aspect_range{i}, aspect_hist(i), percent);
    fprintf(log_fid, '  %s: %d 像素 (%.2f%%)\n', aspect_range{i}, aspect_hist(i), percent);
end

% 识别各个坡向区域（用于结果评估）
fprintf('\n定义坡向分区...\n');
fprintf(log_fid, '\n定义坡向分区...\n');

% 使用修正的坡向定义坡向区域
north_slope_mask = (aspect >= 337.5 | aspect < 22.5) & ~isnan(dem);
south_slope_mask = (aspect >= 157.5 & aspect < 202.5) & ~isnan(dem);
east_slope_mask = (aspect >= 67.5 & aspect < 112.5) & ~isnan(dem);
west_slope_mask = (aspect >= 247.5 & aspect < 292.5) & ~isnan(dem);

% 如果南坡或西坡像素为0，尝试扩大角度范围
if sum(south_slope_mask(:)) == 0 || sum(west_slope_mask(:)) == 0
    fprintf('检测到南坡或西坡像素为0，尝试扩大角度范围\n');
    fprintf(log_fid, '检测到南坡或西坡像素为0，尝试扩大角度范围\n');
    
    % 扩大角度范围
    north_slope_mask = (aspect >= 315 | aspect < 45) & ~isnan(dem);
    south_slope_mask = (aspect >= 135 & aspect < 225) & ~isnan(dem);
    east_slope_mask = (aspect >= 45 & aspect < 135) & ~isnan(dem);
    west_slope_mask = (aspect >= 225 & aspect < 315) & ~isnan(dem);
end

valid_pixels = sum(~isnan(dem(:)));
fprintf('北坡像元数量: %d (%.1f%%)\n', sum(north_slope_mask(:)), 100*sum(north_slope_mask(:))/valid_pixels);
fprintf('南坡像元数量: %d (%.1f%%)\n', sum(south_slope_mask(:)), 100*sum(south_slope_mask(:))/valid_pixels);
fprintf('东坡像元数量: %d (%.1f%%)\n', sum(east_slope_mask(:)), 100*sum(east_slope_mask(:))/valid_pixels);
fprintf('西坡像元数量: %d (%.1f%%)\n', sum(west_slope_mask(:)), 100*sum(west_slope_mask(:))/valid_pixels);

fprintf(log_fid, '北坡像元数量: %d (%.1f%%)\n', sum(north_slope_mask(:)), 100*sum(north_slope_mask(:))/valid_pixels);
fprintf(log_fid, '南坡像元数量: %d (%.1f%%)\n', sum(south_slope_mask(:)), 100*sum(south_slope_mask(:))/valid_pixels);
fprintf(log_fid, '东坡像元数量: %d (%.1f%%)\n', sum(east_slope_mask(:)), 100*sum(east_slope_mask(:))/valid_pixels);
fprintf(log_fid, '西坡像元数量: %d (%.1f%%)\n', sum(west_slope_mask(:)), 100*sum(west_slope_mask(:))/valid_pixels);

% 坡向分布合理性检查
directional_sum = sum(north_slope_mask(:)) + sum(south_slope_mask(:)) + ...
                  sum(east_slope_mask(:)) + sum(west_slope_mask(:));
directional_percent = 100 * directional_sum / valid_pixels;

fprintf('主要坡向区域占总有效像元的 %.1f%%\n', directional_percent);
fprintf(log_fid, '主要坡向区域占总有效像元的 %.1f%%\n', directional_percent);

if directional_percent < 40
    warning('主要坡向区域占比较低，可能表明坡向计算有问题或地形较为平坦');
    fprintf(log_fid, 'WARNING: 主要坡向区域占比较低，可能表明坡向计算有问题或地形较为平坦\n');
end

%% 3. 初始化阴影累积矩阵
shadow_count = zeros(rows, cols);  % 阴影次数
day_steps_count = height(day_alt_az);  % 白天时间步数

%% 4. 主计算循环 - 计算阴影时长
fprintf('\n====== 开始阴影时长计算 ======\n');
fprintf(log_fid, '\n====== 开始阴影时长计算 ======\n');

% 记录每个坡向分区的阴影统计数据
north_shadow_stats = zeros(day_steps_count, 1);
south_shadow_stats = zeros(day_steps_count, 1);
east_shadow_stats = zeros(day_steps_count, 1);
west_shadow_stats = zeros(day_steps_count, 1);

% 如果启用调试模式，准备存储用于可视化的数据
if debug_mode
    % 选择几个关键时间点进行可视化
    viz_indices = round(linspace(1, day_steps_count, min(5, day_steps_count)));
    viz_data = struct('TimeStep', {}, 'Altitude', {}, 'Azimuth', {}, 'ShadowMask', {});
end

% 主循环: 对每个太阳位置计算阴影
for i = 1:day_steps_count
    % 获取当前太阳位置
    altitude = day_alt_az.Altitude(i);
    azimuth = day_alt_az.Azimuth(i);
    
    % 计算阴影掩膜
    fprintf('时间步 %d/%d: 计算阴影 [太阳位置: 高度角=%.2f°, 方位角=%.2f°]...', ...
            i, day_steps_count, altitude, azimuth);
    shadow_mask = compute_shadow_mask(dem, azimuth, altitude);
    
    % 更新阴影计数
    shadow_count = shadow_count + shadow_mask;
    
    % 计算各坡向区域的阴影百分比
    north_shadow_percent = 100 * sum(shadow_mask(north_slope_mask)) / sum(north_slope_mask(:));
    south_shadow_percent = 100 * sum(shadow_mask(south_slope_mask)) / sum(south_slope_mask(:));
    east_shadow_percent = 100 * sum(shadow_mask(east_slope_mask)) / sum(east_slope_mask(:));
    west_shadow_percent = 100 * sum(shadow_mask(west_slope_mask)) / sum(west_slope_mask(:));
    
    % 保存坡向阴影统计
    north_shadow_stats(i) = north_shadow_percent;
    south_shadow_stats(i) = south_shadow_percent;
    east_shadow_stats(i) = east_shadow_percent;
    west_shadow_stats(i) = west_shadow_percent;
    
    % 输出当前时间步的阴影覆盖率
    total_shadow_percent = 100 * sum(shadow_mask(:)) / sum(~isnan(dem(:)));
    fprintf('完成 (总体阴影覆盖率: %.1f%%)\n', total_shadow_percent);
    fprintf(log_fid, '时间步 %d: 太阳位置 [%.2f°, %.2f°], 总体阴影覆盖率: %.1f%%\n', ...
            i, altitude, azimuth, total_shadow_percent);
    fprintf(log_fid, '  北坡阴影: %.1f%%, 南坡阴影: %.1f%%, 东坡阴影: %.1f%%, 西坡阴影: %.1f%%\n', ...
            north_shadow_percent, south_shadow_percent, east_shadow_percent, west_shadow_percent);
    
    % 如果是调试模式且当前时间步在可视化列表中，保存当前阴影分布
    if debug_mode && ismember(i, viz_indices)
        viz_entry = struct('TimeStep', i, 'Altitude', altitude, 'Azimuth', azimuth, ...
                          'ShadowMask', shadow_mask);
        viz_data(end+1) = viz_entry;
    end
end

% 计算阴影时长 (小时)
shadow_duration = shadow_count * time_interval;

%% 5. 数据分析和统计
fprintf('\n====== 阴影时长分析 ======\n');
fprintf(log_fid, '\n====== 阴影时长分析 ======\n');

% 计算平均阴影时长和百分比
valid_mask = ~isnan(dem);
mean_shadow_duration = mean(shadow_duration(valid_mask));
max_shadow_duration = max(shadow_duration(valid_mask));
total_day_hours = day_steps_count * time_interval;
mean_shadow_percent = 100 * mean_shadow_duration / total_day_hours;

fprintf('白天总小时数: %.2f 小时\n', total_day_hours);
fprintf('平均阴影时长: %.2f 小时 (%.1f%%的白天时间)\n', mean_shadow_duration, mean_shadow_percent);
fprintf('最长阴影时长: %.2f 小时 (%.1f%%的白天时间)\n', max_shadow_duration, 100*max_shadow_duration/total_day_hours);
fprintf(log_fid, '白天总小时数: %.2f 小时\n', total_day_hours);
fprintf(log_fid, '平均阴影时长: %.2f 小时 (%.1f%%的白天时间)\n', mean_shadow_duration, mean_shadow_percent);
fprintf(log_fid, '最长阴影时长: %.2f 小时 (%.1f%%的白天时间)\n', max_shadow_duration, 100*max_shadow_duration/total_day_hours);

% 计算各坡向区域的平均阴影时长
north_shadow_duration = mean(shadow_duration(north_slope_mask));
south_shadow_duration = mean(shadow_duration(south_slope_mask));
east_shadow_duration = mean(shadow_duration(east_slope_mask));
west_shadow_duration = mean(shadow_duration(west_slope_mask));

fprintf('\n各坡向区域平均阴影时长:\n');
fprintf('北坡: %.2f 小时 (%.1f%%的白天时间)\n', north_shadow_duration, 100*north_shadow_duration/total_day_hours);
fprintf('南坡: %.2f 小时 (%.1f%%的白天时间)\n', south_shadow_duration, 100*south_shadow_duration/total_day_hours);
fprintf('东坡: %.2f 小时 (%.1f%%的白天时间)\n', east_shadow_duration, 100*east_shadow_duration/total_day_hours);
fprintf('西坡: %.2f 小时 (%.1f%%的白天时间)\n', west_shadow_duration, 100*west_shadow_duration/total_day_hours);

fprintf(log_fid, '\n各坡向区域平均阴影时长:\n');
fprintf(log_fid, '北坡: %.2f 小时 (%.1f%%的白天时间)\n', north_shadow_duration, 100*north_shadow_duration/total_day_hours);
fprintf(log_fid, '南坡: %.2f 小时 (%.1f%%的白天时间)\n', south_shadow_duration, 100*south_shadow_duration/total_day_hours);
fprintf(log_fid, '东坡: %.2f 小时 (%.1f%%的白天时间)\n', east_shadow_duration, 100*east_shadow_duration/total_day_hours);
fprintf(log_fid, '西坡: %.2f 小时 (%.1f%%的白天时间)\n', west_shadow_duration, 100*west_shadow_duration/total_day_hours);

%% 6. 统计阴影时长与地形参数的关系
fprintf('\n====== 统计阴影时长与地形参数的关系 ======\n');
fprintf(log_fid, '\n====== 统计阴影时长与地形参数的关系 ======\n');

% 准备分析数据
valid_pixels = ~isnan(dem) & ~isnan(shadow_duration);
dem_valid = dem(valid_pixels);
slope_valid = slope(valid_pixels);
aspect_valid = aspect(valid_pixels);
shadow_valid = shadow_duration(valid_pixels);

% 对高程进行分段统计
dem_min = min(dem_valid);
dem_max = max(dem_valid);
dem_range = dem_max - dem_min;
dem_bins = linspace(dem_min, dem_max, 11);  % 10个bins
dem_labels = cell(length(dem_bins)-1, 1);

fprintf('\n高程与阴影时长关系:\n');
fprintf(log_fid, '\n高程与阴影时长关系:\n');
fprintf('高程范围: %.2f - %.2f 米\n', dem_min, dem_max);
fprintf(log_fid, '高程范围: %.2f - %.2f 米\n', dem_min, dem_max);

% 准备高程统计数据存储
dem_stats = zeros(length(dem_bins)-1, 4);  % [bin_start, bin_end, mean_shadow, pixel_count]

for i = 1:length(dem_bins)-1
    bin_start = dem_bins(i);
    bin_end = dem_bins(i+1);
    bin_mask = dem_valid >= bin_start & dem_valid < bin_end;
    bin_shadow = shadow_valid(bin_mask);
    
    if ~isempty(bin_shadow)
        mean_bin_shadow = mean(bin_shadow);
        bin_pixel_count = sum(bin_mask);
        dem_stats(i, :) = [bin_start, bin_end, mean_bin_shadow, bin_pixel_count];
        
        dem_labels{i} = sprintf('%.0f-%.0f米', bin_start, bin_end);
        fprintf('  高程 %.0f-%.0f米: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                bin_start, bin_end, mean_bin_shadow, bin_pixel_count);
        fprintf(log_fid, '  高程 %.0f-%.0f米: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                bin_start, bin_end, mean_bin_shadow, bin_pixel_count);
    else
        dem_stats(i, :) = [bin_start, bin_end, NaN, 0];
        dem_labels{i} = sprintf('%.0f-%.0f米', bin_start, bin_end);
        fprintf('  高程 %.0f-%.0f米: 无有效数据\n', bin_start, bin_end);
        fprintf(log_fid, '  高程 %.0f-%.0f米: 无有效数据\n', bin_start, bin_end);
    end
end

% 对坡度进行分段统计
slope_bins = 0:10:90;  % 0-10度, 10-20度, ..., 80-90度
slope_labels = cell(length(slope_bins)-1, 1);

fprintf('\n坡度与阴影时长关系:\n');
fprintf(log_fid, '\n坡度与阴影时长关系:\n');

% 准备坡度统计数据存储
slope_stats = zeros(length(slope_bins)-1, 4);  % [bin_start, bin_end, mean_shadow, pixel_count]

for i = 1:length(slope_bins)-1
    bin_start = slope_bins(i);
    bin_end = slope_bins(i+1);
    bin_mask = slope_valid >= bin_start & slope_valid < bin_end;
    bin_shadow = shadow_valid(bin_mask);
    
    if ~isempty(bin_shadow)
        mean_bin_shadow = mean(bin_shadow);
        bin_pixel_count = sum(bin_mask);
        slope_stats(i, :) = [bin_start, bin_end, mean_bin_shadow, bin_pixel_count];
        
        slope_labels{i} = sprintf('%.0f-%.0f度', bin_start, bin_end);
        fprintf('  坡度 %.0f-%.0f度: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                bin_start, bin_end, mean_bin_shadow, bin_pixel_count);
        fprintf(log_fid, '  坡度 %.0f-%.0f度: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                bin_start, bin_end, mean_bin_shadow, bin_pixel_count);
    else
        slope_stats(i, :) = [bin_start, bin_end, NaN, 0];
        slope_labels{i} = sprintf('%.0f-%.0f度', bin_start, bin_end);
        fprintf('  坡度 %.0f-%.0f度: 无有效数据\n', bin_start, bin_end);
        fprintf(log_fid, '  坡度 %.0f-%.0f度: 无有效数据\n', bin_start, bin_end);
    end
end

% 对坡向进行分段统计
aspect_bins = [0, 45, 90, 135, 180, 225, 270, 315, 360];  % 每45度一段
aspect_labels = {'北(337.5-22.5)', '东北(22.5-67.5)', '东(67.5-112.5)', ...
                '东南(112.5-157.5)', '南(157.5-202.5)', '西南(202.5-247.5)', ...
                '西(247.5-292.5)', '西北(292.5-337.5)'};

fprintf('\n坡向与阴影时长关系:\n');
fprintf(log_fid, '\n坡向与阴影时长关系:\n');

% 准备坡向统计数据存储
aspect_stats = zeros(length(aspect_bins)-1, 4);  % [bin_start, bin_end, mean_shadow, pixel_count]

for i = 1:length(aspect_bins)-1
    bin_start = aspect_bins(i);
    bin_end = aspect_bins(i+1);
    
    % 特殊处理北向坡（跨越0度）
    if i == 8  % 最后一段 315-360
        bin_mask = aspect_valid >= bin_start & aspect_valid <= bin_end;
    elseif i == 1  % 第一段 0-45
        bin_mask = aspect_valid >= bin_start & aspect_valid < bin_end;
    else
        bin_mask = aspect_valid >= bin_start & aspect_valid < bin_end;
    end
    
    bin_shadow = shadow_valid(bin_mask);
    
    if ~isempty(bin_shadow)
        mean_bin_shadow = mean(bin_shadow);
        bin_pixel_count = sum(bin_mask);
        aspect_stats(i, :) = [bin_start, bin_end, mean_bin_shadow, bin_pixel_count];
        
        fprintf('  %s: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                aspect_labels{i}, mean_bin_shadow, bin_pixel_count);
        fprintf(log_fid, '  %s: 平均阴影时长 %.2f 小时 (%d像素)\n', ...
                aspect_labels{i}, mean_bin_shadow, bin_pixel_count);
    else
        aspect_stats(i, :) = [bin_start, bin_end, NaN, 0];
        fprintf('  %s: 无有效数据\n', aspect_labels{i});
        fprintf(log_fid, '  %s: 无有效数据\n', aspect_labels{i});
    end
end

%% 7. 生成图表和输出结果
fprintf('\n====== 生成图表和输出结果 ======\n');
fprintf(log_fid, '\n====== 生成图表和输出结果 ======\n');

% 绘制阴影时长分布图
figure('Name', '阴影时长分布', 'Position', [100, 100, 800, 600]);
imagesc(shadow_duration);
colormap(flipud(hot));  % 热图颜色映射，反转使深色表示长阴影时间
colorbar;
title('阴影时长分布 (小时)');
axis image;
saveas(gcf, fullfile(output_dir, 'shadow_duration_map.png'));
fprintf('已保存阴影时长分布图: %s\n', fullfile(output_dir, 'shadow_duration_map.png'));
fprintf(log_fid, '已保存阴影时长分布图: %s\n', fullfile(output_dir, 'shadow_duration_map.png'));

% 绘制高程与阴影时长关系图
figure('Name', '高程与阴影时长', 'Position', [100, 100, 800, 400]);
bar(1:size(dem_stats, 1), dem_stats(:, 3));
xticklabels(dem_labels);
xtickangle(45);
xlabel('高程范围 (米)');
ylabel('平均阴影时长 (小时)');
title('高程与阴影时长关系');
grid on;
saveas(gcf, fullfile(output_dir, 'elevation_shadow_relationship.png'));
fprintf('已保存高程与阴影关系图: %s\n', fullfile(output_dir, 'elevation_shadow_relationship.png'));
fprintf(log_fid, '已保存高程与阴影关系图: %s\n', fullfile(output_dir, 'elevation_shadow_relationship.png'));

% 绘制坡度与阴影时长关系图
figure('Name', '坡度与阴影时长', 'Position', [100, 100, 800, 400]);
bar(1:size(slope_stats, 1), slope_stats(:, 3));
xticklabels(slope_labels);
xtickangle(45);
xlabel('坡度范围 (度)');
ylabel('平均阴影时长 (小时)');
title('坡度与阴影时长关系');
grid on;
saveas(gcf, fullfile(output_dir, 'slope_shadow_relationship.png'));
fprintf('已保存坡度与阴影关系图: %s\n', fullfile(output_dir, 'slope_shadow_relationship.png'));
fprintf(log_fid, '已保存坡度与阴影关系图: %s\n', fullfile(output_dir, 'slope_shadow_relationship.png'));

% 绘制坡向与阴影时长关系图
figure('Name', '坡向与阴影时长', 'Position', [100, 100, 800, 400]);
% 使用极坐标图更好地表示坡向关系
subplot(1, 2, 1);
bar(1:size(aspect_stats, 1), aspect_stats(:, 3));
xticklabels(aspect_labels);
xtickangle(45);
xlabel('坡向');
ylabel('平均阴影时长 (小时)');
title('坡向与阴影时长关系（柱状图）');
grid on;

subplot(1, 2, 2);
polar_angles = deg2rad((aspect_stats(:, 1) + aspect_stats(:, 2)) / 2);  % 各方位的中心角
polar_values = aspect_stats(:, 3);
polar_values(isnan(polar_values)) = 0;  % 处理NaN值
polarplot(polar_angles, polar_values, 'o-', 'LineWidth', 2, 'MarkerSize', 8);
thetalim([0 360]);
thetaticks(0:45:315);
thetaticklabels({'北(0°)', '东北(45°)', '东(90°)', '东南(135°)', ...
                '南(180°)', '西南(225°)', '西(270°)', '西北(315°)'});
title('坡向与阴影时长关系（极坐标图）');

% 保存图像
saveas(gcf, fullfile(output_dir, 'aspect_shadow_relationship.png'));
fprintf('已保存坡向与阴影关系图: %s\n', fullfile(output_dir, 'aspect_shadow_relationship.png'));
fprintf(log_fid, '已保存坡向与阴影关系图: %s\n', fullfile(output_dir, 'aspect_shadow_relationship.png'));

% 绘制阴影时长的散点关系图
figure('Name', '地形参数与阴影时长散点关系', 'Position', [100, 100, 900, 700]);

% 高程与阴影时长散点图
subplot(2, 2, 1);
scatter(dem_valid, shadow_valid, 5, 'b', 'filled', 'MarkerFaceAlpha', 0.2);
hold on;
[dem_sorted, idx] = sort(dem_valid);
shadow_sorted = shadow_valid(idx);
window_size = round(length(dem_sorted) / 50);  % 使用移动平均平滑曲线
shadow_smoothed = movmean(shadow_sorted, window_size);
plot(dem_sorted, shadow_smoothed, 'r-', 'LineWidth', 2);
xlabel('高程 (米)');
ylabel('阴影时长 (小时)');
title('高程与阴影时长关系');
grid on;

% 坡度与阴影时长散点图
subplot(2, 2, 2);
scatter(slope_valid, shadow_valid, 5, 'g', 'filled', 'MarkerFaceAlpha', 0.2);
hold on;
[slope_sorted, idx] = sort(slope_valid);
shadow_sorted = shadow_valid(idx);
shadow_smoothed = movmean(shadow_sorted, window_size);
plot(slope_sorted, shadow_smoothed, 'r-', 'LineWidth', 2);
xlabel('坡度 (度)');
ylabel('阴影时长 (小时)');
title('坡度与阴影时长关系');
grid on;

% 坡向与阴影时长散点图
subplot(2, 2, 3);
scatter(aspect_valid, shadow_valid, 5, 'm', 'filled', 'MarkerFaceAlpha', 0.2);
hold on;
% 生成坡向的连续曲线比较困难，因为坡向是环形的(0度和360度相同)
% 使用移动窗口平均
aspect_bins_fine = 0:5:355;
aspect_means = zeros(size(aspect_bins_fine));
for bin = 1:length(aspect_bins_fine)
    bin_center = aspect_bins_fine(bin);
    bin_mask = aspect_valid >= bin_center-10 & aspect_valid < bin_center+10;
    bin_data = shadow_valid(bin_mask);
    
    if ~isempty(bin_data)
        aspect_means(bin) = mean(bin_data);
    else
        aspect_means(bin) = NaN;
    end
end
% 处理NaN值
aspect_means = fillmissing(aspect_means, 'nearest');
plot(aspect_bins_fine, aspect_means, 'r-', 'LineWidth', 2);
xlabel('坡向 (度)');
ylabel('阴影时长 (小时)');
title('坡向与阴影时长关系');
xticks([0 45 90 135 180 225 270 315 360]);
xticklabels({'北(0°)', '东北(45°)', '东(90°)', '东南(135°)', ...
            '南(180°)', '西南(225°)', '西(270°)', '西北(315°)', '北(360°)'});
xlim([0 360]);
grid on;

% 阴影时长直方图
subplot(2, 2, 4);
histogram(shadow_valid, 20);
xlabel('阴影时长 (小时)');
ylabel('像素数量');
title('阴影时长分布直方图');
grid on;

% 保存图像
saveas(gcf, fullfile(output_dir, 'shadow_duration_relationships.png'));
fprintf('已保存地形参数与阴影时长关系图: %s\n', ...
        fullfile(output_dir, 'shadow_duration_relationships.png'));
fprintf(log_fid, '已保存地形参数与阴影时长关系图: %s\n', ...
        fullfile(output_dir, 'shadow_duration_relationships.png'));

% 如果开启调试模式，绘制几个时间点的阴影分布
if debug_mode && ~isempty(viz_data)
    fprintf('\n绘制不同时间点的阴影分布...\n');
    fprintf(log_fid, '\n绘制不同时间点的阴影分布...\n');
    
    for v = 1:length(viz_data)
        vd = viz_data(v);
        
        figure('Name', sprintf('时间步 %d 阴影分布', vd.TimeStep), 'Position', [100, 100, 800, 600]);
        
        % 绘制阴影掩膜
        imagesc(vd.ShadowMask);
        colormap([1 1 1; 0.3 0.3 0.3]);  % 白色=无阴影，灰色=阴影
        title(sprintf('时间步 %d 阴影分布 - 太阳位置: 高度角=%.1f°, 方位角=%.1f°', ...
               vd.TimeStep, vd.Altitude, vd.Azimuth));
        axis image;
        
        % 保存图像
        saveas(gcf, fullfile(output_dir, sprintf('shadow_timestep_%03d.png', vd.TimeStep)));
    end
    
    fprintf('已保存 %d 个时间点的阴影分布图\n', length(viz_data));
    fprintf(log_fid, '已保存 %d 个时间点的阴影分布图\n', length(viz_data));
end

% 创建白天时段的坡向区域阴影变化图
figure('Name', '白天各坡向区域阴影百分比变化', 'Position', [100, 100, 900, 600]);
time_indices = 1:day_steps_count;
plot(time_indices, north_shadow_stats, 'b-', 'LineWidth', 2);
hold on;
plot(time_indices, south_shadow_stats, 'r-', 'LineWidth', 2);
plot(time_indices, east_shadow_stats, 'g-', 'LineWidth', 2);
plot(time_indices, west_shadow_stats, 'm-', 'LineWidth', 2);
xlabel('时间步');
ylabel('阴影覆盖率 (%)');
title('白天各坡向区域阴影百分比变化');
legend('北坡', '南坡', '东坡', '西坡', 'Location', 'best');
grid on;

% 添加太阳高度角信息
yyaxis right;
plot(time_indices, day_alt_az.Altitude, 'k--', 'LineWidth', 1.5);
ylabel('太阳高度角 (度)');

% 保存图像
saveas(gcf, fullfile(output_dir, 'aspect_shadow_changes.png'));
fprintf('已保存各坡向区域阴影变化图: %s\n', ...
        fullfile(output_dir, 'aspect_shadow_changes.png'));
fprintf(log_fid, '已保存各坡向区域阴影变化图: %s\n', ...
        fullfile(output_dir, 'aspect_shadow_changes.png'));

%% 8. 保存结果为GeoTIFF和Excel表格
fprintf('\n保存计算结果...\n');
fprintf(log_fid, '\n保存计算结果...\n');

% 保存阴影时长为GeoTIFF
try
    geotiffwrite(fullfile(output_dir, 'shadow_duration.tif'), shadow_duration, geo_ref);
    fprintf('成功保存阴影时长GeoTIFF文件\n');
    fprintf(log_fid, '成功保存阴影时长GeoTIFF文件\n');
catch ME
    warning('%s', sprintf('GeoTIFF保存失败: %s', ME.message));
    fprintf(log_fid, '警告: GeoTIFF保存失败: %s\n', ME.message);
    
    % 尝试保存为普通TIFF
    try
        % 转换为uint16进行TIFF保存
        shadow_tiff = uint16(65535 * shadow_duration / max(shadow_duration(:)));
        shadow_tiff(isnan(shadow_duration)) = 0;
        
        imwrite(shadow_tiff, fullfile(output_dir, 'shadow_duration.tif'));
        fprintf('已保存为普通TIFF文件（重新缩放）\n');
        fprintf(log_fid, '已保存为普通TIFF文件（重新缩放）\n');
    catch ME2
        warning('%s', sprintf('普通TIFF保存也失败: %s', ME2.message));
        fprintf(log_fid, '警告: 普通TIFF保存也失败: %s\n', ME2.message);
        
        % 最后尝试 - 保存为.mat文件
        save(fullfile(output_dir, 'shadow_duration.mat'), 'shadow_duration');
        fprintf('已保存为MATLAB .mat文件\n');
        fprintf(log_fid, '已保存为MATLAB .mat文件\n');
    end
end

% 准备Excel表格数据
% 1. 高程与阴影时长
dem_excel = array2table(dem_stats, 'VariableNames', {'ElevLow', 'ElevHigh', 'MeanShadow', 'PixelCount'});
dem_excel.ElevRange = dem_labels;

% 2. 坡度与阴影时长
slope_excel = array2table(slope_stats, 'VariableNames', {'SlopeLow', 'SlopeHigh', 'MeanShadow', 'PixelCount'});
slope_excel.SlopeRange = slope_labels;

% 3. 坡向与阴影时长
aspect_excel = array2table(aspect_stats, 'VariableNames', {'AspectLow', 'AspectHigh', 'MeanShadow', 'PixelCount'});
aspect_excel.AspectRange = aspect_labels';

% 4. 总体统计
overall_stats = table({dem_path}, {sunpos_file}, mean_shadow_duration, max_shadow_duration, ...
                     total_day_hours, mean_shadow_percent, ...
                     north_shadow_duration, south_shadow_duration, east_shadow_duration, west_shadow_duration, ...
                     'VariableNames', {'DEM文件', '太阳位置文件', '平均阴影时长', '最长阴影时长', ...
                                      '白天总小时数', '平均阴影百分比', ...
                                      '北坡平均阴影时长', '南坡平均阴影时长', '东坡平均阴影时长', '西坡平均阴影时长'});

% 创建时间序列统计
time_stats = table((1:day_steps_count)', day_alt_az.Altitude, day_alt_az.Azimuth, ...
                   north_shadow_stats, south_shadow_stats, east_shadow_stats, west_shadow_stats, ...
                   'VariableNames', {'时间步', '太阳高度角', '太阳方位角', ...
                                    '北坡阴影百分比', '南坡阴影百分比', '东坡阴影百分比', '西坡阴影百分比'});

% 保存Excel表格
try
    % 创建Excel文件
    excel_file = fullfile(output_dir, 'shadow_statistics.xlsx');
    
    % 写入不同表格到不同工作表
    writetable(overall_stats, excel_file, 'Sheet', '总体统计');
    writetable(dem_excel, excel_file, 'Sheet', '高程与阴影');
    writetable(slope_excel, excel_file, 'Sheet', '坡度与阴影');
    writetable(aspect_excel, excel_file, 'Sheet', '坡向与阴影');
    writetable(time_stats, excel_file, 'Sheet', '时间序列');
    
    fprintf('成功保存统计数据到Excel: %s\n', excel_file);
    fprintf(log_fid, '成功保存统计数据到Excel: %s\n', excel_file);
catch ME
    warning('%s', sprintf('Excel保存失败: %s', ME.message));
    fprintf(log_fid, '警告: Excel保存失败: %s\n', ME.message);
    
    % 尝试保存为CSV文件
    try
        writetable(overall_stats, fullfile(output_dir, 'overall_stats.csv'));
        writetable(dem_excel, fullfile(output_dir, 'dem_shadow_stats.csv'));
        writetable(slope_excel, fullfile(output_dir, 'slope_shadow_stats.csv'));
        writetable(aspect_excel, fullfile(output_dir, 'aspect_shadow_stats.csv'));
        writetable(time_stats, fullfile(output_dir, 'time_series_stats.csv'));
        
        fprintf('已保存统计数据为CSV文件\n');
        fprintf(log_fid, '已保存统计数据为CSV文件\n');
    catch ME2
        warning('%s', sprintf('CSV保存也失败: %s', ME2.message));
        fprintf(log_fid, '警告: CSV保存也失败: %s\n', ME2.message);
    end
end

% 关闭日志文件
if log_fid ~= 1
    fclose(log_fid);
end
fprintf('====== 阴影时长计算完成! 结果已保存至: %s ======\n', output_dir);
end

function [fx, fy] = gradient_horn(dem, cell_size_x, cell_size_y)
% 使用Horn方法计算地形梯度
% 比简单的gradient()更稳健的方法
% 参考: Horn, B. (1981). Hill Shading and the Reflectance Map

[rows, cols] = size(dem);
fx = zeros(rows, cols);
fy = zeros(rows, cols);

% 对每个内部像素，使用3x3邻域
for i = 2:rows-1
    for j = 2:cols-1
        % Horn方法，按距离加权
        fx(i,j) = ((dem(i-1,j+1) + 2*dem(i,j+1) + dem(i+1,j+1)) - ...
                   (dem(i-1,j-1) + 2*dem(i,j-1) + dem(i+1,j-1))) / (8 * cell_size_x);
                
        fy(i,j) = ((dem(i+1,j-1) + 2*dem(i+1,j) + dem(i+1,j+1)) - ...
                   (dem(i-1,j-1) + 2*dem(i-1,j) + dem(i-1,j+1))) / (8 * cell_size_y);
    end
end

% 处理边缘
fx(1,:) = fx(2,:);
fx(rows,:) = fx(rows-1,:);
fx(:,1) = fx(:,2);
fx(:,cols) = fx(:,cols-1);

fy(1,:) = fy(2,:);
fy(rows,:) = fy(rows-1,:);
fy(:,1) = fy(:,2);
fy(:,cols) = fy(:,cols-1);
end

function shadow_mask = compute_shadow_mask(dem, azimuth, altitude)
% 计算给定太阳位置下的阴影掩膜
% 输入:
%   dem - 数字高程模型
%   azimuth - 太阳方位角 (度)，北方为0，顺时针增加
%   altitude - 太阳高度角 (度)
% 输出:
%   shadow_mask - 与dem大小相同的逻辑数组，true表示阴影区域

[rows, cols] = size(dem);
shadow_mask = false(rows, cols);

% 阴影计算前检查
if altitude <= 0
    % 太阳低于地平线，全部为阴影
    shadow_mask(:,:) = true;
    return;
end

% 角度转换为弧度
azimuth_rad = deg2rad(azimuth);
altitude_rad = deg2rad(altitude);

% 估计单元格大小
cell_size = 30; % 默认为30米

% 计算光线方向向量（太阳光线的反方向）
% 修正后的代码：从太阳方向来的光线，应该是反方向
dx = -sin(azimuth_rad);  % 反方向
dy = cos(azimuth_rad);   % 反方向

% 估计最大搜索步数
elevation_range = max(dem(:)) - min(dem(~isnan(dem(:))));
tan_alt = tan(altitude_rad);
if tan_alt > 0
    max_steps = ceil(elevation_range / (tan_alt * cell_size)) + 10;
else
    max_steps = 1000; % 安全值
end

% 尝试使用并行计算加速阴影计算
try
    % 检查是否可用并行计算
    if license('test', 'Distrib_Computing_Toolbox') && ~isempty(gcp('nocreate'))
        parfor i = 1:rows
            row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size);
            shadow_mask(i,:) = row_shadow;
        end
    else
        % 使用串行计算
        for i = 1:rows
            row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size);
            shadow_mask(i,:) = row_shadow;
        end
    end
catch
    % 如果辅助函数失败，回退到简单方法
    for i = 1:rows
        for j = 1:cols
            if isnan(dem(i,j))
                continue;
            end
            
            % 从当前点开始沿光线反方向搜索遮挡物
            current_elev = dem(i,j);
            x = j;
            y = i;
            is_shadowed = false;
            
            % 沿光线反方向步进搜索
            for step = 1:max_steps
                x = x + dx;
                y = y + dy;
                
                % 超出DEM范围则停止
                if x < 1 || x > cols || y < 1 || y > rows
                    break;
                end
                
                % 获取整数位置
                x_int = round(x);
                y_int = round(y);
                
                % 确保在边界内
                if x_int < 1 || x_int > cols || y_int < 1 || y_int > rows
                    continue;
                end
                
                % 检查该点的高程
                if ~isnan(dem(y_int, x_int))
                    % 计算此步骤处太阳光线的高度
                    ray_height = current_elev + step * cell_size * tan(altitude_rad);
                    
                    % 如果地形高度超过了光线高度，则被遮挡
                    if dem(y_int, x_int) > ray_height
                        is_shadowed = true;
                        break;
                    end
                end
            end
            
            shadow_mask(i,j) = is_shadowed;
        end
    end
end
end

function row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size)
% 计算单行阴影的辅助函数（用于并行计算）
% 使用修正后的光线方向
row_shadow = false(1, cols);
for j = 1:cols
    if isnan(dem(i,j))
        continue;
    end
    
    % 从当前点开始沿光线反方向搜索
    current_elev = dem(i,j);
    x = j;
    y = i;
    is_shadowed = false;
    
    % 沿光线反方向步进搜索
    for step = 1:max_steps
        x = x + dx;
        y = y + dy;
        
        % 超出DEM范围则停止
        if x < 1 || x > cols || y < 1 || y > size(dem, 1)
            break;
        end
        
        % 获取整数位置
        x_int = round(x);
        y_int = round(y);
        
        % 确保在边界内
        if x_int < 1 || x_int > cols || y_int < 1 || y_int > size(dem, 1)
            continue;
        end
        
        % 检查该点的高程
        if ~isnan(dem(y_int, x_int))
            ray_height = current_elev + step * cell_size * tan(altitude_rad);
            if dem(y_int, x_int) > ray_height
                is_shadowed = true;
                break;
            end
        end
    end
    
    row_shadow(j) = is_shadowed;
end
end

