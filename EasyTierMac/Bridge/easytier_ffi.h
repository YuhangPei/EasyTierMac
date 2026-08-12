#ifndef EASYTIER_FFI_H
#define EASYTIER_FFI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *key;
    const char *value;
} EasyTierKeyValuePair;

int32_t parse_config(const char *cfg_str);
int32_t run_network_instance(const char *cfg_str);
int32_t retain_network_instance(const char *const *instance_names, size_t length);
int32_t delete_network_instance(const char *const *instance_names, size_t length);
int32_t list_instance(EasyTierKeyValuePair *infos, size_t max_length);
int32_t collect_network_infos(EasyTierKeyValuePair *infos, size_t max_length);
int32_t set_tun_fd(const char *instance_name, int32_t fd);

int32_t call_json_rpc(
    const char *service_name,
    const char *method_name,
    const char *domain_name,
    const char *payload_json,
    const char **out_response_json
);

void get_error_msg(const char **out);
void free_string(const char *value);

#ifdef __cplusplus
}
#endif

#endif
